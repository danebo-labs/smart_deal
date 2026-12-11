# frozen_string_literal: true

module Rag
  # Applicability: whether a retrieved document is the manual of the equipment
  # the technician reported.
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
      # «Monarch Nice3000New» arrives as one name: its model is the word that
      # carries the digits.
      values += values.flat_map { |value| value.to_s.split.grep(/\d/) }
      values.filter_map { |value| DocumentIdentityCatalog.designator_label(value).presence }.uniq
    end

    def self.catalog_entry(chunk)
      key = source_key(chunk)
      return nil if key.blank?

      DocumentIdentityCatalog.current.entries_for_object_key(key).find { |entry|
        DocumentIdentityCatalog.effectively_confirmed?(entry)
      }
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

    private_class_method :equipment_matches?, :brand_conflict?, :designator_needles, :catalog_entry, :source_key, :chunk_metadata
  end
end
