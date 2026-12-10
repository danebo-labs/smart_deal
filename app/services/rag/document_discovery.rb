# frozen_string_literal: true

module Rag
  # Suggests manuals. It does not write Document Focus and it does not add
  # chunks to the answer. With no focus, published sources take precedence
  # over catalog matches. With a focus, an abstention may run one outside
  # Retrieve whose chunks stay out of the prompt.
  class DocumentDiscovery
    MAX_CARDS = 2
    ABSTENTION_TOP_K = 3
    CITED_LABEL = "CITED"
    OUTSIDE_LABEL = "OUTSIDE_FOCUS"

    Result = Data.define(:cards, :action, :manufacturer, :label) do
      def payload
        return nil if cards.empty?

        {
          cards: cards.map { |card| card_hash(card, label) },
          tie_at_top: false,
          selected_document_uid: nil,
          message: nil,
          focus_mode: action,
          focus_action: label
        }
      end

      private

      def card_hash(card, label)
        {
          document_uid: card.document_uid,
          kb_document_id: card.kb_document_id,
          display_name: card.display_name,
          label: card.label,
          text: card.text,
          knowledge_scope: card.knowledge_scope,
          provenance: card.provenance,
          action: action,
          action_label: label
        }
      end
    end

    class << self
      def call(question:, viewer_account:, session: nil, doc_refs: [], published_citations: [], abstained: false, retriever: nil, entries: nil,
               discovery_query: nil, allow_outside: true)
        new(
          question: question,
          viewer_account: viewer_account,
          session: session,
          doc_refs: doc_refs,
          published_citations: published_citations,
          abstained: abstained,
          retriever: retriever,
          entries: entries,
          discovery_query: discovery_query,
          allow_outside: allow_outside
        ).call
      end
    end

    def initialize(question:, viewer_account:, session:, doc_refs:, published_citations:, abstained:, retriever:, entries:,
                   discovery_query: nil, allow_outside: true)
      @question = question.to_s
      @discovery_query = discovery_query.presence || @question
      @allow_outside = allow_outside
      @viewer_account = viewer_account
      @session = session
      @doc_refs = Array(doc_refs)
      @published_citations = Array(published_citations)
      @abstained = abstained
      @retriever = retriever
      @entries = entries || Rag::DocumentIdentityCatalog.current.entries
    end

    def call
      return Result.new(cards: [], action: "add", manufacturer: nil, label: nil) if @viewer_account.nil? || @question.blank?

      focus_ids = focused_ids
      action = contradiction? ? "replace" : "add"
      cards = if focus_ids.any? && @abstained
        abstention_cards(focus_ids)
      elsif focus_ids.any?
        focused_cards(focus_ids)
      else
        open_cards
      end
      Result.new(
        cards: dedupe(cards).first(MAX_CARDS),
        action: action,
        manufacturer: mentioned_manufacturer,
        label: action_label(action, focus_ids)
      )
    end

    private

    def action_label(action, focus_ids)
      if @session.is_a?(FieldCases::TurnContext)
        return I18n.t("rag.case_focus_add") if action == "add" && focus_ids.any?

        return I18n.t("rag.case_focus_select")
      end

      if action == "replace"
        I18n.t("rag.manual_focus_replace")
      elsif focus_ids.empty?
        I18n.t("rag.manual_focus_select")
      else
        I18n.t("rag.manual_focus_add")
      end
    end

    def open_cards
      unless @abstained
        sources = published_citation_cards
        return sources if sources.any?
      end
      # A catalog match alone cannot locate a component or a connection.
      if @session.is_a?(FieldCases::TurnContext) && Rag::QueryEntities.requested_relation(@question).intersect?(%i[location connection])
        return []
      end

      designator_cards + citation_cards
    end

    def published_citation_cards
      uris = @published_citations.filter_map do |citation|
        ref_value(ref_value(citation, :metadata), :original_source_uri).presence ||
          ref_value(ref_value(citation, :location), :uri).presence
      end
      label = I18n.t("rag.manual_discovery_published_source")
      uris.uniq.lazy.filter_map do |uri|
        document = document_for_uri(uri)
        manual_card(document, CITED_LABEL, label) if document
      end.uniq(&:kb_document_id).first(MAX_CARDS)
    end

    def focused_cards(focus_ids)
      complementary = complementary_component?
      conflicting = contradiction?
      pool = if complementary
        offer(component_matches, Rag::ManualCandidateRanker::EXACT_DESIGNATOR_LABEL, I18n.t("rag.manual_discovery_component"))
      elsif conflicting
        designator_cards + brand_cards
      else
        designator_cards
      end
      pool.reject do |card|
        focus_ids.include?(card.kb_document_id.to_i) ||
          (!conflicting && duplicates_focus?(card))
      end
    end

    def duplicates_focus?(card)
      candidate = @entries.find { |entry| entry_value(entry, :document_id).to_s == card.document_uid.to_s }
      return false unless candidate

      mentioned = designator_labels(candidate) & designator_words(@question)
      return false if mentioned.empty?

      keys = focus_uris.filter_map { |uri| KbDocument.canonical_source(uri)&.last }
      @entries.any? do |entry|
        keys.include?(entry_value(entry, :s3_key)) && equipment_entry?(entry) &&
          (mentioned - designator_labels(entry)).empty?
      end
    end

    def abstention_cards(focus_ids)
      retrieved = outside_cards(focus_ids)
      return retrieved if retrieved.any?

      focused_cards(focus_ids)
    end

    def designator_cards
      offer(exact_entries, Rag::ManualCandidateRanker::EXACT_DESIGNATOR_LABEL, Rag::ManualCandidateRanker::EXACT_DESIGNATOR_TEXT)
    end

    def brand_cards
      offer(brand_entries, Rag::ManualCandidateRanker::BRAND_ONLY_LABEL, Rag::ManualCandidateRanker::BRAND_ONLY_TEXT)
    end

    def offer(list, label, text)
      Rag::ManualCandidateRanker.offer_entries(
        list,
        viewer_account: @viewer_account,
        label: label,
        text: text
      )
    end

    def citation_cards
      uri = dominant_uri
      return [] if uri.blank?

      document = document_for_uri(uri)
      return [] unless document

      [ cited_card(document) ]
    end

    def outside_cards(focus_ids)
      return [] unless @allow_outside && @retriever

      result = @retriever.call(@discovery_query, ABSTENTION_TOP_K)
      chunks = result.is_a?(Hash) ? (result[:chunks] || result["chunks"]) : result
      uris = focus_uris
      Array(chunks).filter_map { |chunk|
        uri = chunk_uri(chunk)
        next if uri.blank? || uris.include?(uri)

        document = document_for_uri(uri)
        next unless document
        next if focus_ids.include?(document.id)

        outside_card(document)
      }
    rescue StandardError => e
      Rails.logger.warn("Document discovery retrieve failed: #{e.message}")
      []
    end

    def cited_card(document)
      manual_card(document, CITED_LABEL, I18n.t("rag.manual_discovery_cited"))
    end

    def outside_card(document)
      manual_card(document, OUTSIDE_LABEL, I18n.t("rag.manual_discovery_outside"))
    end

    def manual_card(document, label, text)
      scope = Rag::KnowledgeScopePolicy.scope_for(document, viewer_account: @viewer_account)
      Rag::ManualCandidateRanker::Card.new(
        document_uid: document.document_uid.to_s,
        display_name: document.display_name.to_s,
        score: 0,
        label: label,
        text: text,
        knowledge_scope: scope,
        provenance: scope == Rag::ManualCandidateRanker::GENERAL_SCOPE ? Rag::ManualCandidateRanker::GENERAL_PROVENANCE : Rag::ManualCandidateRanker::PRIVATE_PROVENANCE,
        kb_document_id: document.id
      )
    end

    def exact_entries
      matches = designator_matches(designator_words(@question))
      equipment = matches.select { |entry| equipment_entry?(entry) }
      equipment.any? ? equipment : matches
    end

    # Equality with designator_label. The "+" stays, so CEA15 is not CEA15+
    # and VF5 is not VF5+. An equipment designator in the same question is
    # the candidate; component entries do not take that card.
    def designator_matches(words)
      return [] if words.empty?

      @entries.select { |entry|
        designator_labels(entry).any? { |label| words.include?(label) }
      }
    end

    def designator_words(text)
      Rag::DocumentIdentityCatalog.designator_label(text).split
    end

    def designator_labels(entry)
      Array(entry_value(entry, :designators)).filter_map { |item|
        Rag::DocumentIdentityCatalog.designator_label(designator_text(item)).presence
      }
    end

    def designator_text(item)
      return item[:value] || item["value"] if item.is_a?(Hash)

      item
    end

    def equipment_entry?(entry)
      entry_value(entry, :role).to_s == "equipment"
    end

    def brand_entries
      brand = mentioned_manufacturer
      return [] if brand.blank?

      @entries.select { |entry|
        Array(entry_value(entry, :brands)).any? { |item| normalize(item) == brand }
      }
    end

    def dominant_uri
      counts = Hash.new(0)
      @doc_refs.each do |ref|
        uri = ref_value(ref, :source_uri).to_s
        counts[uri] += 1 if uri.present?
      end
      return nil if counts.empty?

      top_count = counts.values.max
      winners = counts.select { |_uri, count| count == top_count }.keys
      return nil unless winners.one?

      winners.first
    end

    def document_for_uri(uri)
      identity = KbDocument.canonical_source(uri)
      return nil if identity.nil?

      _bucket, key = identity
      scope = KbDocument.where(account_id: @viewer_account.id).or(KbDocument.danebo_general)
      matches = scope.where(s3_key: [ key, uri ]).select { |row| row.canonical_source == identity }
      return nil unless matches.one?
      return nil unless Rag::KnowledgeScopePolicy.authorized?(matches.first, viewer_account: @viewer_account)

      matches.first
    end

    def contradiction?
      return false if focused_ids.empty? || complementary_component?

      brand = mentioned_manufacturer
      return false if brand.blank? || @session.nil?

      suggestion = Struct.new(:manufacturer, :model_tokens).new(brand, [])
      Rag::FocusNotice.pin_conflict(session: @session, suggestion: suggestion).present?
    end

    def component_matches
      designator_matches(designator_words(@question)).select { |entry| entry_value(entry, :role).to_s == "component" }
    end

    def complementary_component?
      return false if component_matches.empty? || !@session.respond_to?(:active_episode)

      episode = ActiveEpisode.parse(@session.active_episode)
      declarations = [ @question, episode&.fact("manufacturer")&.dig("value"),
                       *Array(episode&.identifiers).pluck("value") ].compact.map { |item| normalize(item) }
      sources = focus_uris.map { |uri| KbDocument.canonical_source(uri) }
      @entries.any? do |entry|
        next false unless equipment_entry?(entry) && sources.include?(KbDocument.canonical_source(entry_value(entry, :s3_key)))

        Array(entry_value(entry, :brands)).any? do |brand|
          label = normalize(brand)
          label.present? && declarations.any? { |text| text.match?(/\b#{Regexp.escape(label)}\b/) }
        end
      end
    end

    def mentioned_manufacturer
      normalized = normalize(@question)
      labels = Rag::ActiveEpisodeTurn::MANUFACTURERS.map { |brand| normalize(brand) }
      labels += @entries.flat_map { |entry| Array(entry_value(entry, :brands)).map { |brand| normalize(brand) } }
      labels.compact_blank.uniq.sort_by { |label| -label.length }.find { |label|
        normalized.match?(/\b#{Regexp.escape(label)}\b/)
      }
    end

    def focused_ids
      return [] unless @session.respond_to?(:document_focus_entries)
      return [] if @session.respond_to?(:uses_document_focus?) && !@session.uses_document_focus?

      @session.document_focus_entries.map { |entry| entry["kb_document_id"].to_i }
    end

    def focus_uris
      return [] unless @session.respond_to?(:document_focus_entries)

      @session.document_focus_entries.map { |entry| entry["source_uri"].to_s }.compact_blank
    end

    def chunk_uri(chunk)
      return chunk.to_s unless chunk.is_a?(Hash)

      chunk[:original_source_uri].presence ||
        chunk["original_source_uri"].presence ||
        chunk[:location_uri].presence ||
        chunk["location_uri"].presence ||
        chunk[:bedrock_source_uri].presence ||
        chunk["bedrock_source_uri"].presence
    end

    def dedupe(cards)
      seen = {}
      cards.each_with_object([]) do |card, kept|
        id = card.kb_document_id.to_i
        next if id.zero? || seen[id]

        seen[id] = true
        kept << card
      end
    end

    def entry_value(entry, key)
      if entry.is_a?(Hash)
        entry[key] || entry[key.to_s]
      elsif entry.respond_to?(key)
        entry.public_send(key)
      end
    end

    def ref_value(ref, key)
      return nil unless ref.is_a?(Hash)

      ref[key] || ref[key.to_s]
    end

    def normalize(raw)
      Rag::FollowupQueryRewriter.normalize_label(raw)
    end

    # The posted row is still the equipment manual only when the live episode
    # declares that designator. A client field is not an input. A known model
    # must equal the designator. A component role is not a candidate.
    def self.equipment_candidate?(session:, document:, viewer_account:)
      return false if session.nil? || document.nil? || viewer_account.nil?

      entry = Rag::DocumentIdentityCatalog.current.for_document(document)
      return false unless entry&.role == "equipment"

      episode = Rag::ActiveEpisode.parse(session.active_episode)
      return false if episode.blank?

      labels = Array(entry.designators).filter_map { |value|
        Rag::DocumentIdentityCatalog.designator_label(value).presence
      }
      return false if labels.empty?
      return false unless episode_declares_designator?(episode, labels)
      return false unless manufacturer_still_matches?(episode, entry)

      bound = bound_equipment_document(entry, viewer_account)
      bound&.id == document.id
    end

    def self.episode_declares_designator?(episode, labels)
      model = known_equipment_value(episode, "model")
      if model
        return labels.include?(Rag::DocumentIdentityCatalog.designator_label(model))
      end

      declared = Array(episode.identifiers).flat_map { |item|
        Rag::DocumentIdentityCatalog.designator_label(item["value"]).split
      }
      labels.any? { |label| declared.include?(label) }
    end
    private_class_method :episode_declares_designator?

    def self.manufacturer_still_matches?(episode, entry)
      manufacturer = known_equipment_value(episode, "manufacturer")
      return true if manufacturer.blank?

      brands = Array(entry.brands).map { |brand| Rag::FollowupQueryRewriter.normalize_label(brand) }
      brands.include?(Rag::FollowupQueryRewriter.normalize_label(manufacturer))
    end
    private_class_method :manufacturer_still_matches?

    def self.known_equipment_value(episode, key)
      fact = episode.fact(key)
      return nil unless fact.is_a?(Hash) && fact["status"] == "known"

      fact["value"].to_s.strip.presence
    end
    private_class_method :known_equipment_value

    def self.bound_equipment_document(entry, viewer_account)
      candidate = {
        document_id: entry.document_id,
        s3_key: entry.s3_key,
        catalog_account_id: entry.account_id
      }
      rows = Rag::KnowledgeScopePolicy.rows_for_catalog_candidates([ candidate ])
      Rag::KnowledgeScopePolicy.bind_catalog_candidate(
        candidate, rows: rows, viewer_account: viewer_account
      )
    end
    private_class_method :bound_equipment_document
  end
end
