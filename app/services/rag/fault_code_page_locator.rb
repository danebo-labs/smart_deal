# frozen_string_literal: true

module Rag
  # Retrieval layer, fault-code turns only. Vector search ranks a fault
  # listing's row poorly: one row page names several codes, and the
  # technician spells the code his own way («error 42» for Err42). Every
  # manual page carries the index line ingestion wrote for it. This class
  # shows Haiku that per-page index for the manuals of this job (those the
  # turn's search returned and those the identity catalog proves) and asks
  # for the pages that hold the reported code's row. Only those pages are
  # read, and each is checked against its own sidecar. The index is a cached
  # prompt prefix: the next code turn of the same manuals reads it from cache.
  #
  # One Haiku call, no Retrieve, no writes. Haiku only chooses pages: the
  # answer still quotes nothing but the manuals' text.
  class FaultCodePageLocator
    MAX_DOCUMENTS = 3
    MAX_ROW_PAGES = 2
    MAX_CHUNKS = 4
    # Keeps a request under the long-prompt price step (100k tokens).
    MAX_INDEX_CHARS = 240_000
    MAX_TOKENS = 300
    TIMEOUT = 20
    ROW_SCORE = 1.0
    TRACKING_ROUTE = "fault_code_pages"
    SYSTEM_PROMPT = Rails.root.join("app/prompts/bedrock/fault_code_pages.txt").read.freeze
    TOOL_NAME = "locate_pages"
    TOOL = {
      name: TOOL_NAME,
      description: "Las páginas de la fila del código, por documento (D1, D2, ...) y número de página.",
      input_schema: {
        type: "object",
        properties: { row_pages: {
      type: "array",
      items: {
        type: "object",
        properties: { document: { type: "string" }, page: { type: "integer" } },
        required: %w[document page],
        additionalProperties: false
      } } },
        required: %w[row_pages],
        additionalProperties: false
      }
    }.freeze
    S3_URI = %r{\As3://(?<bucket>[^/]+)/(?<key>.+)\z}

    Document = Data.define(:label, :name, :bucket, :prefix, :source_key, :account_id)
    Result = Data.define(:chunks, :trace)

    # @param store_for [#call] bucket name -> object with list_keys, download, download_head
    # @param client [#messages] Anthropic client; the companion's by default
    def initialize(store_for: nil, client: nil, attribution: {}, correlation_id: nil)
      @store_for = store_for || ->(bucket) { S3DocumentsService.new(bucket_name: bucket) }
      @stores = {}
      @client = client
      @attribution = attribution.to_h.symbolize_keys
      @correlation_id = correlation_id
    end

    # @param code [String] the code as the technician reported it
    # @param chunks [Array<Hash>] this turn's evidence after the identity scope
    # @param catalog_documents [Array<KbDocument>] documents the catalog proves for this job
    def call(code:, equipment:, observations:, chunks:, catalog_documents: [])
      documents = candidate_documents(chunks, catalog_documents)
      return skipped("no_documents") if documents.empty?

      indexes = documents.to_h { |document| [ document.label, page_index(document) ] }
      return skipped("no_index") if indexes.values.all?(&:empty?)

      listed = listed_pages(documents, indexes)
      rows, usage = choose(index_block(documents, listed), case_lines(code, equipment, observations), listed)
      by_label = rows.empty?
      rows = labelled_pages(code, indexes) if by_label
      located = read_pages(rows, documents, indexes)
      Result.new(chunks: located, trace: trace("located", documents, rows, located, usage).merge("row_label" => (by_label && rows.any?) || nil).compact)
    rescue StandardError => error
      Rails.logger.warn("[FAULT_CODE_PAGES] skipped #{error.class}: #{error.message.to_s.first(200)}")
      skipped("unavailable", error_class: error.class.name)
    end

    private

    def skipped(reason, error_class: nil)
      Result.new(chunks: [], trace: { "result" => reason, "error_class" => error_class }.compact)
    end

    # The documents of the evidence that are not reference only, in their
    # order, then those the catalog proves for the job.
    def candidate_documents(chunks, catalog_documents)
      found = {}
      Array(chunks).each do |chunk|
        next if DocumentIdentityScope.reference_only_chunk?(chunk)

        location = chunk[:location_uri].to_s.match(S3_URI)
        metadata = chunk[:metadata].to_h.stringify_keys
        source = metadata["original_source_uri"].presence
        next unless location && source

        prefix = location[:key].rpartition("/").first
        found[prefix] ||= [ metadata["canonical_name"].presence || metadata["original_filename"].to_s,
          location[:bucket], prefix, source, metadata["account_id"].to_s ]
      end
      Array(catalog_documents).each do |document|
        asset = BulkUploadAsset.where(kb_document_id: document.id, status: "complete").where.not(chunks_s3_prefix: [ nil, "" ]).last
        next unless asset

        prefix = asset.chunks_s3_prefix.delete_suffix("/")
        found[prefix] ||= [ document.display_name.to_s, KbDocument::KB_BUCKET, prefix,
          "s3://#{KbDocument::KB_BUCKET}/#{KbDocument.object_key_for_match(document.s3_key)}", document.account_id.to_s ]
      end
      found.values.first(MAX_DOCUMENTS).each_with_index.map do |(name, bucket, prefix, source, account), index|
        Document.new(label: "D#{index + 1}", name: name, bucket: bucket, prefix: prefix, source_key: source, account_id: account)
      end
    end

    def store(bucket)
      @stores[bucket] ||= @store_for.call(bucket)
    end

    def page_index(document)
      FaultCodePageIndex.new(store: store(document.bucket)).pages(document.prefix)
    end

    # The tool, the instructions and the index end at the cache breakpoint;
    # the case text follows it.
    def choose(prefix, case_text, indexes)
      payload = {
        model: CompanionDirectAnswer::ANTHROPIC_MODEL_ID,
        max_tokens: MAX_TOKENS,
        system: SYSTEM_PROMPT,
        tools: [ TOOL.merge(strict: true) ],
        tool_choice: { type: "tool", name: TOOL_NAME },
        messages: [ { role: "user", content: [
          { type: "text", text: prefix, cache_control: { type: "ephemeral" } },
          { type: "text", text: case_text }
        ] } ]
      }
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      model_id = CompanionDirectAnswer.tracking_model_id
      response = LocalPassLedger.protect!(
        operation: "converse_message", model_id: model_id,
        input_tokens: LocalPassLedger.text_chars(payload), output_tokens: MAX_TOKENS
      ) { client.messages.create(**payload) }
      LocalPassLedger.settle_usage!(response, model_id: model_id)
      latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
      native = JSON.parse(response.to_json)
      usage = native["usage"].to_h
      track_usage(usage, latency_ms, model_id)
      input = Array(native["content"]).find { |block| block["type"] == "tool_use" }&.dig("input").to_h
      [ valid_pages(input["row_pages"], indexes, MAX_ROW_PAGES),
        usage.slice("input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")
          .merge("latency_ms" => latency_ms) ]
    end

    # The companion's test seam first, as the generator reads it.
    def client
      @client ||= Thread.current[:companion_direct_anthropic] || begin
        key = ENV["ANTHROPIC_API_KEY"].presence || Rails.application.credentials.dig(:anthropic, :api_key)
        raise BedrockRagService::BedrockServiceError, "anthropic_api_key_missing" if key.blank?

        Anthropic::Client.new(api_key: key, max_retries: 0, timeout: TIMEOUT)
      end
    end

    # Each document gets an equal share of MAX_INDEX_CHARS; a short manual
    # leaves its unused share to the longer ones. Pages past a document's
    # share are not listed and cannot be chosen.
    def listed_pages(documents, indexes)
      lines = documents.to_h { |document|
        [ document.label, indexes.fetch(document.label).map { |page| [ page, "#{document.label} p#{page.page}: #{page.line}" ] } ]
      }
      budget = MAX_INDEX_CHARS
      pending = lines.keys.sort_by { |label| lines[label].sum { |_, line| line.size + 1 } }
      pending.each_with_index.to_h do |label, position|
        share = budget / (pending.size - position)
        used = 0
        kept = lines[label].take_while { |_, line| (used += line.size + 1) <= share }
        budget -= kept.sum { |_, line| line.size + 1 }
        [ label, kept.map(&:first) ]
      end
    end

    def index_block(documents, listed)
      lines = [ "Manuales:" ]
      documents.each do |document|
        lines << "#{document.label} = #{document.name}"
        listed.fetch(document.label).each { |page| lines << "#{document.label} p#{page.page}: #{page.line}" }
      end
      lines.join("\n")
    end

    def case_lines(code, equipment, observations)
      lines = [ "Código reportado: «#{code}»" ]
      lines << "Equipo que nombró el técnico: #{equipment.join(', ')}" if equipment.present?
      lines << "Lo que dijo el técnico: #{observations.join(' ')}" if observations.present?
      lines.join("\n")
    end

    # The index line names the codes that head a page's groups, not every
    # row. When no line names what the technician read, the row is on the
    # page where that label heads a table row. A label that heads rows on
    # more pages than a listing spreads one code over names nothing.
    def labelled_pages(code, indexes)
      label = FollowupQueryRewriter.normalize_label(code)
      # «error 2014» is the row «2014»: the word that carries the number.
      labels = [ label, *label.split.select { |word| word.match?(/\d/) } ].compact_blank.uniq
      return [] if labels.empty?

      pages = indexes.flat_map { |document, rows| rows.select { |row| row.rows.intersect?(labels) }.map { |row| [ document, row.page ] } }
      pages.size <= MAX_ROW_PAGES ? pages : []
    end

    # Only listed pages, each once.
    def valid_pages(list, indexes, limit)
      Array(list).filter_map { |item|
        next unless item.is_a?(Hash)

        label = item["document"].to_s.strip.upcase
        page = item["page"].to_i
        [ label, page ] if indexes.key?(label) && indexes[label].any? { |row| row.page == page }
      }.uniq.first(limit)
    end

    # Each chosen page's chunks, kept only when the chunk's own sidecar names
    # the same document, account and page.
    def read_pages(pages, documents, indexes)
      by_label = documents.index_by(&:label)
      located = []
      pages.each do |label, page|
        entry = indexes.fetch(label).find { |row| row.page == page }
        entry.keys.each do |key|
          return located if located.size >= MAX_CHUNKS

          chunk = read_chunk(by_label.fetch(label), key, page)
          located << chunk if chunk
        end
      end
      located
    end

    def read_chunk(document, key, page)
      bucket = store(document.bucket)
      body = bucket.download(key)
      raw = bucket.download("#{key}.metadata.json")
      return if body.blank? || raw.blank?

      metadata = JSON.parse(raw).fetch("metadataAttributes", nil)
      return unless metadata.is_a?(Hash)
      return unless metadata["original_source_uri"].to_s.unicode_normalize(:nfc) == document.source_key.to_s.unicode_normalize(:nfc)
      return unless metadata["account_id"].to_s == document.account_id && metadata["page_number"].to_i == page

      {
        content: body.dup.force_encoding(Encoding::UTF_8).scrub, metadata: metadata,
        location_uri: "s3://#{document.bucket}/#{key}", score: ROW_SCORE, fault_code_page: "row"
      }
    rescue JSON::ParserError
      nil
    end

    def trace(result, documents, rows, located, usage)
      {
        "result" => result,
        "documents" => documents.map { |document| { "label" => document.label, "name" => document.name, "prefix" => document.prefix } },
        "row_pages" => rows.map { |label, page| "#{label} p#{page}" },
        "chunks" => located.pluck(:location_uri),
        "usage" => usage
      }
    end

    def track_usage(usage, latency_ms, model_id)
      input_tokens = usage["input_tokens"].to_i
      return if input_tokens <= 0

      TrackBedrockQueryJob.perform_later(
        source: "semantic_analysis", route: TRACKING_ROUTE, model_id: model_id, token_source: "provider_usage",
        input_tokens: input_tokens, output_tokens: usage["output_tokens"].to_i, latency_ms: latency_ms,
        cache_read_tokens: usage["cache_read_input_tokens"], cache_creation_tokens: usage["cache_creation_input_tokens"],
        correlation_id: @correlation_id, user_query: nil,
        account_id: @attribution[:account_id], user_id: @attribution[:user_id],
        conversation_session_id: @attribution[:conversation_session_id]
      )
    rescue StandardError => error
      Rails.logger.warn("FaultCodePageLocator failed to enqueue usage tracking: #{error.class}")
    end
  end
end
