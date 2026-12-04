# frozen_string_literal: true

require "digest"

module Rag
  # Definition catalog for one companion turn, read from the chunk directory
  # of each document already retrieved. It lists and reads that directory
  # once, keeps the pages in Rails.cache, and never writes, embeds, or calls
  # Retrieve. A process that set CompanionDefinitionCatalog.current keeps it.
  class CompanionDefinitionSource
    MAX_DOCUMENTS = 3
    MAX_DOCUMENT_CHUNKS = 200
    CACHE_VERSION = "v1"
    CACHE_TTL = 7.days
    MAX_TABLE_PAGES = 4
    MAX_TABLE_PROBES = 10
    CHUNK_FILE = /chunk_p(?<page>\d+)_\d+\.txt\z/
    S3_URI = %r{\As3://(?<bucket>[^/]+)/(?<key>.+)\z}

    class << self
      def invalidate!(prefix)
        return false if prefix.blank?

        Rails.cache.delete(cache_key(prefix))
      end

      def cache_key(prefix)
        "companion_definition_pages/#{CACHE_VERSION}/#{Digest::SHA256.hexdigest(prefix.to_s)}"
      end
    end

    # @param store_for [#call] bucket name -> object with list_keys(prefix:) and download(key)
    def initialize(store_for: nil)
      @store_for = store_for || ->(bucket) { S3DocumentsService.new(bucket_name: bucket) }
      @stores = {}
    end

    def catalog_for(chunks)
      current = CompanionDefinitionCatalog.current
      return current if current

      pages = documents(chunks).flat_map { |document| pages_for(document) }
      pages.empty? ? nil : CompanionDefinitionCatalog.from_pages(pages)
    end

    def mark_retrieved_tables(chunks, labels:)
      return chunks if labels.blank?

      selected = labels.map { |label| CompanionDefinitionCatalog.normalize_cell(label) }
      chunks.map do |chunk|
        next chunk if DocumentIdentityScope.reference_only_chunk?(chunk) || !section_key(chunk[:metadata].to_h.stringify_keys)

        matches = CompanionDefinitionCatalog.table_labels(chunk[:content]) & selected
        matches.empty? ? chunk : chunk.merge(companion_table: matches)
      end
    end

    # Retrieve can favor an adjacent table with a similar identifier. Its
    # already scoped section bounds this lookup. Check each candidate's own
    # sidecar before it reaches the generator, even in a mixed manual.
    def table_chunks(catalog, chunks:, labels:)
      return [] unless catalog && labels.any?

      seeds = chunks.reject { |chunk| DocumentIdentityScope.reference_only_chunk?(chunk) }
      sections = seeds.filter_map { |chunk| section_key(chunk[:metadata].to_h.stringify_keys) }.to_set
      return [] if sections.empty?

      covered = seeds.flat_map { |chunk| CompanionDefinitionCatalog.table_labels(chunk[:content]) }.to_set
      labels = labels.map { |label| CompanionDefinitionCatalog.normalize_cell(label) }.uniq - covered.to_a
      return [] if labels.empty?

      documents = sections.map(&:first).to_set
      found = []
      probes = 0
      catalog.table_pages(labels).each do |page|
        next unless documents.include?(page["document_key"]) && page["storage_key"].present?
        next if page.fetch("matched_labels").all? { |label| covered.include?(label) }
        break if probes >= MAX_TABLE_PROBES || found.size >= MAX_TABLE_PAGES

        probes += 1
        metadata = page_metadata(page)
        next unless metadata && sections.include?(section_key(metadata)) && metadata["page_number"].to_i == page["page"].to_i

        found << { content: page["text"], metadata: metadata,
          location_uri: "s3://#{page['bucket']}/#{page['storage_key']}", identity_applicability: "compatible",
          companion_table: page.fetch("matched_labels") }
        covered.merge(page.fetch("matched_labels"))
      end
      found
    end

    private

    def section_key(metadata)
      key, account, section = metadata.values_at("original_source_uri", "account_id", "section_identity")
      [ key, account.to_s, section ] if key.present? && account.present? && section.present?
    end

    def page_metadata(page)
      bucket = page.fetch("bucket")
      store = @stores[bucket] ||= @store_for.call(bucket)
      raw = store.download("#{page.fetch('storage_key')}.metadata.json")
      envelope = JSON.parse(raw) if raw.present?
      attributes = envelope["metadataAttributes"] if envelope.is_a?(Hash)
      attributes if attributes.is_a?(Hash)
    rescue JSON::ParserError
      nil
    end

    def documents(chunks)
      found = {}
      Array(chunks).each do |chunk|
        next if DocumentIdentityScope.reference_only_chunk?(chunk)

        location = chunk[:location_uri].to_s.match(S3_URI)
        next unless location

        metadata = chunk[:metadata].to_h.stringify_keys
        key = metadata["original_source_uri"].presence || metadata["document_id"].presence
        prefix = location[:key].rpartition("/").first
        next if key.blank? || prefix.blank? || found.key?(prefix)

        found[prefix] = { bucket: location[:bucket], prefix: prefix, key: key, metadata: metadata }
        break if found.size >= MAX_DOCUMENTS
      end
      found.values
    end

    def pages_for(document)
      cached = Rails.cache.read(self.class.cache_key(document[:prefix]))
      rows = cached.is_a?(Array) ? cached : read_directory(document)
      rows.map do |row|
        row.merge(
          "document_key" => document[:key],
          "bucket" => document[:bucket],
          "storage_key" => "#{document[:prefix]}/#{row['filename']}",
          "name" => document[:metadata]["canonical_name"].presence || document[:metadata]["original_filename"].to_s
        )
      end
    end

    def read_directory(document)
      store = @stores[document[:bucket]] ||= @store_for.call(document[:bucket])
      keys = Array(store.list_keys(prefix: "#{document[:prefix]}/")).select { |key| key.match?(CHUNK_FILE) }.sort
      rows = keys.first(MAX_DOCUMENT_CHUNKS).filter_map do |key|
        body = store.download(key)
        next if body.blank?

        text = DocumentIdentityScope.omit_terminal_evidence_records(body.dup.force_encoding(Encoding::UTF_8).scrub)
        {
          "page" => key.match(CHUNK_FILE)[:page].to_i,
          "filename" => key.rpartition("/").last,
          "provenance" => "chunk #{key}",
          "text" => text
        }
      end
      Rails.cache.write(self.class.cache_key(document[:prefix]), rows, expires_in: CACHE_TTL) if rows.any?
      rows
    end
  end
end
