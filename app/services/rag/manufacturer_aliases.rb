# frozen_string_literal: true

module Rag
  # Grounding data: one manufacturer under the names technicians and manuals
  # use for it ("TKE", "Thyssen", "ThyssenKrupp"), from
  # config/manufacturer_aliases.yml. Case and accents do not matter. A name
  # outside the table is returned unchanged. The interpreter receives the
  # names a turn mentions; the catalog compares brands by manufacturer.
  module ManufacturerAliases
    PATH = Rails.root.join("config/manufacturer_aliases.yml")
    MAX_ALIAS_WORDS = 3

    module_function

    def canonical(name)
      text = name.to_s.squish
      return text if text.empty?

      index.fetch(FollowupQueryRewriter.normalize_label(text), text)
    end

    def label(name)
      FollowupQueryRewriter.normalize_label(canonical(name))
    end

    # The manufacturers a text names, with the words it used.
    def mentions(text)
      words = text.to_s.split
      found = (1..MAX_ALIAS_WORDS).flat_map do |size|
        words.each_cons(size).filter_map do |group|
          written = group.join(" ")
          name = index[FollowupQueryRewriter.normalize_label(written)]
          { "written" => written.delete_suffix(".").delete_suffix(","), "manufacturer" => name } if name
        end
      end
      found.uniq { |item| item["manufacturer"] }
    end

    def index
      @index ||= begin
        raw = YAML.safe_load_file(PATH, permitted_classes: [], aliases: false) || {}
        raw.fetch("manufacturers", {}).each_with_object({}) do |(name, aliases), map|
          ([ name ] + Array(aliases)).each { |item| map[FollowupQueryRewriter.normalize_label(item)] = name }
        end.freeze
      end
    end
  end
end
