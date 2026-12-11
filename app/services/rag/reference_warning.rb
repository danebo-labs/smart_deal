# frozen_string_literal: true

module Rag
  # The applicability sentence is published once per document in the episode,
  # and at most once per turn. A document whose confirmed identity matches the
  # equipment never gets it. The episode stores the document token. The
  # sentence itself is not compared.
  class ReferenceWarning
    def self.confirmed_equipment?(episode, chunk)
      active = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      return false if active.nil? || active.blank?

      entry = catalog_entry(chunk)
      entry.present? && equipment_matches?(active, entry)
    end

    # Display names of the retrieved documents that are the reported
    # equipment's own, in retrieval order.
    def self.own_document_names(episode, chunks)
      active = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      return [] if active.nil? || active.blank?

      Array(chunks).filter_map { |chunk|
        entry = catalog_entry(chunk)
        entry.display_name.presence if entry && equipment_matches?(active, entry)
      }.uniq
    end

    def self.notice(episode:, chunks:, locale: I18n.locale)
      active = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      return nil if active.nil? || active.blank?

      return nil if published_this_turn?(active)

      remembered = remembered_tokens(active)
      fresh = conditional_tokens(active, chunks).reject { |token| remembered.include?(token) }
      return nil if fresh.empty?

      tokens = (remembered + fresh).uniq.last(4)
      active.reference_warnings = tokens
      Thread.current[:reference_warnings] = { "episode_id" => active.episode_id.to_s, "tokens" => tokens, "published" => true }
      I18n.t("rag.controller_reference_boundary", locale: locale)
    end

    # More documents than the episode remembers could otherwise each look new
    # to a second caller in the same turn.
    def self.published_this_turn?(episode)
      payload = Thread.current[:reference_warnings]
      payload.is_a?(Hash) && payload["published"] == true && payload["episode_id"] == episode.episode_id.to_s
    end

    def self.keep!(episode)
      payload = Thread.current[:reference_warnings]
      Thread.current[:reference_warnings] = nil
      return unless episode.respond_to?(:reference_warnings=)
      return unless payload.is_a?(Hash) && payload["episode_id"] == episode.episode_id.to_s

      episode.reference_warnings = ActiveEpisode.sanitize_reference_warnings(payload["tokens"])
    end

    def self.remembered_tokens(episode)
      stored = Array(episode.reference_warnings)
      payload = Thread.current[:reference_warnings]
      if payload.is_a?(Hash) && payload["episode_id"] == episode.episode_id.to_s
        stored += Array(payload["tokens"])
      end
      ActiveEpisode.sanitize_reference_warnings(stored)
    end

    def self.conditional_tokens(episode, chunks)
      Array(chunks).filter_map { |chunk|
        entry = catalog_entry(chunk)
        next if entry && equipment_matches?(episode, entry)

        document_token(chunk, entry)
      }.uniq
    end

    # The document's confirmed designator names the equipment the technician
    # reported. A reported manufacturer can only contradict it: a document
    # without brands, or a case without a manufacturer, still matches.
    def self.equipment_matches?(episode, entry)
      return false unless DocumentIdentityCatalog.effectively_confirmed?(entry)
      return false if entry.generic

      labels = Array(entry.designators).filter_map { |item|
        value = item.is_a?(Hash) ? item["value"] : item
        DocumentIdentityCatalog.designator_label(value).presence
      }
      return false unless labels.any? { |label| designator_needles(episode).include?(label) }

      !brand_conflict?(episode, entry)
    end

    def self.brand_conflict?(episode, entry)
      manufacturer = episode.fact("manufacturer")
      return false unless manufacturer.is_a?(Hash) && manufacturer["status"] == "known"
      return false unless %w[user photo].include?(manufacturer["source"].to_s)

      brands = Array(entry.brands).map { |item| ManufacturerAliases.label(item) }
      brands.any? && brands.exclude?(ManufacturerAliases.label(manufacturer["value"]))
    end

    def self.designator_needles(episode)
      values = %w[model controller].filter_map { |slot|
        fact = episode.fact(slot)
        fact["value"] if fact.is_a?(Hash) && fact["status"] == "known"
      }
      Array(episode.identifiers).each do |row|
        values << (row.is_a?(Hash) ? row["value"] : row)
      end
      values.filter_map { |value| DocumentIdentityCatalog.designator_label(value).presence }.uniq
    end

    def self.catalog_entry(chunk)
      key = source_key(chunk)
      return nil if key.blank?

      DocumentIdentityCatalog.current.entries_for_object_key(key).find { |entry|
        DocumentIdentityCatalog.effectively_confirmed?(entry)
      }
    end

    def self.document_token(chunk, entry)
      raw = entry&.document_id.presence || source_key(chunk)
      return nil if raw.blank?

      Digest::SHA256.hexdigest(raw)[0, 8]
    end

    def self.source_key(chunk)
      meta = chunk_metadata(chunk)
      uri = meta["original_source_uri"].presence || chunk[:location_uri].presence || chunk["location_uri"].presence
      source = KbDocument.canonical_source(uri) if uri.present?
      key = source.is_a?(Array) ? source[1] : nil
      key.presence || uri.to_s.presence
    end

    def self.chunk_metadata(chunk)
      raw = chunk[:metadata] || chunk["metadata"] || {}
      raw.to_h.stringify_keys
    end

    private_class_method :published_this_turn?, :remembered_tokens, :conditional_tokens, :equipment_matches?, :brand_conflict?,
      :designator_needles, :catalog_entry, :document_token, :source_key, :chunk_metadata
  end
end
