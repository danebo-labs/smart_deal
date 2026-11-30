# frozen_string_literal: true

module Stage1Live
  # A page the case ledger carried into a turn's evidence was not searched
  # again, yet it is evidence the generator saw and may cite. Its row is the
  # capture's "cited" row for the same chunk. One reader for the live runner
  # and for the offline reevaluation, so both measure the same thing.
  module LedgerPages
    module_function

    def from(events)
      uris = events.select { |event| event["kind"] == "case_record_sources" }
                   .flat_map { |event| Array(event["sources"]) }
                   .filter_map { |source| source["location_uri"] if source.is_a?(Hash) && source["origin"] == "ledger" }
      return [] if uris.empty?

      events.select { |event| event["kind"] == "retrieval_results" && event["role"].to_s == "cited" }
            .flat_map { |event| Array(event["rows"]) }
            .select { |row| row.is_a?(Hash) && uris.include?(row["uri"]) }
            .map { |row| { "document" => row["document"].to_s.sub(/\s+—\s+p\.\s*\d+\z/, ""), "page" => row["page"], "uri" => row["uri"] } }
    end
  end
end
