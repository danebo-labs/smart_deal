# frozen_string_literal: true

require "digest"

module Rag
  # One line per page of a manual, from the header ingestion writes at the
  # top of every chunk: the page's title line and its [SEARCH_ALIASES: ...].
  # FaultCodePageLocator reads it to find which pages hold a reported code.
  # Reads only the first bytes of each chunk, keeps the index in Rails.cache,
  # never writes to S3 and never calls Retrieve.
  class FaultCodePageIndex
    CACHE_VERSION = "v3"
    CACHE_TTL = 7.days
    MAX_INDEX_CHUNKS = SectionNeighborExpander::MAX_INDEX_CHUNKS
    HEAD_BYTES = 1_200
    # The index terms carry the meaning; a section title only frames them.
    # A page split in several chunks keeps every chunk's terms.
    MAX_TITLE_CHARS = 60
    MAX_LINE_CHARS = 480
    READERS = 8
    CHUNK_FILE = /chunk_p(?<page>\d+)_(?<part>\d+)\.txt\z/
    ALIASES_HEADER = "[SEARCH_ALIASES:"

    Page = Data.define(:page, :keys, :line)

    class << self
      def invalidate!(prefix)
        return false if prefix.blank?

        Rails.cache.delete(cache_key(prefix))
      end

      def cache_key(prefix)
        "fault_code_page_index/#{CACHE_VERSION}/#{Digest::SHA256.hexdigest(prefix.to_s)}"
      end

      # One page's line: the first chunk's title, then each chunk's index
      # terms, each term once.
      def line_for(heads)
        title = nil
        terms = []
        Array(heads).each do |head|
          lines = head.to_s.lines.map(&:strip)
          title ||= lines.find { |line| line.present? && !line.start_with?("[") }.to_s.delete_prefix("#").strip.presence
          aliases = lines.find { |line| line.start_with?(ALIASES_HEADER) }
          terms.concat(aliases.to_s.delete_prefix(ALIASES_HEADER).delete_suffix("]").split(",").map(&:strip))
        end
        terms = terms.compact_blank.uniq(&:downcase)
        [ title&.first(MAX_TITLE_CHARS), terms.join(", ").presence ].compact.join(" | ").first(MAX_LINE_CHARS)
      end
    end

    # @param store [#list_keys, #download_head] the bucket of the chunk folder
    def initialize(store:)
      @store = store
    end

    # Pages in page order, each with its chunk keys and its index line.
    def pages(prefix)
      cached = Rails.cache.read(self.class.cache_key(prefix))
      rows = cached.is_a?(Array) ? cached : build(prefix)
      rows.map { |row| Page.new(page: row["page"], keys: row["keys"], line: row["line"]) }
    end

    private

    def build(prefix)
      keys = Array(@store.list_keys(prefix: "#{prefix}/")).filter_map { |key|
        match = key.match(CHUNK_FILE)
        [ match[:page].to_i, match[:part].to_i, key ] if match
      }.sort.first(MAX_INDEX_CHUNKS)
      heads = read_heads(keys.map(&:last))
      rows = keys.group_by(&:first).map do |page, entries|
        line = self.class.line_for(entries.filter_map { |entry| heads[entry.last].presence })
        { "page" => page, "keys" => entries.map(&:last), "line" => line }
      end
      Rails.cache.write(self.class.cache_key(prefix), rows, expires_in: CACHE_TTL) if rows.any?
      rows
    end

    # A cold folder of a few hundred chunks is read by a few threads at once.
    def read_heads(keys)
      queue = Queue.new
      keys.each { |key| queue << key }
      readers = [ READERS, keys.size ].min
      readers.times { queue << nil }
      heads = Concurrent::Map.new
      Array.new(readers) {
        Thread.new do
          while (key = queue.pop)
            raw = @store.download_head(key, bytes: HEAD_BYTES)
            heads[key] = raw.dup.force_encoding(Encoding::UTF_8).scrub if raw
          end
        end
      }.each(&:join)
      heads
    end
  end
end
