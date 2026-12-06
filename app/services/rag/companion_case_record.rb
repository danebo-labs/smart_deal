# frozen_string_literal: true

require "digest"

module Rag
  # Case file owned by code for one episode of the direct companion.
  # It stores the technician's literal turns only by reading them, the
  # passages cited in a published answer, and the turn outcome. It does not
  # store an applicability judgment. The evidence used on a later turn must
  # pass the current scope and applicability checks.
  class CompanionCaseRecord
    MAX_PASSAGES = 8
    MAX_PASSAGE_CHARS = 12_000
    SEPARATOR = "\n"
    MARKER = /\[(\d+)\]/
    PROVENANCE = "published_citation"
    MAX_SOURCE_QUOTES = 3
    MAX_QUOTE_CHARS = 160

    Retrieval = Data.define(:text, :included, :omitted, :current_truncated, :photo_reference) do
      def initialize(text:, included:, omitted:, current_truncated:, photo_reference: nil)
        super
      end
    end
    Recorded = Data.define(:state, :history_text, :ledger_full, :unresolved)

    class << self
      # Current turn, then the episode's first turn, then the rest from newest
      # to oldest. A turn is copied whole or left out. When the current turn
      # alone is longer than FollowupQueryRewriter::MAX_COMPOSED_CHARS, Retrieve
      # receives its leading characters, current_truncated is true, and every
      # other turn is omitted. The stored message is not cut here.
      # photo_labels are the labels of the accepted reading of the episode
      # photo. When a passage quote already published in this episode names
      # one of them, that label follows the current turn, so Retrieve keeps
      # the line the case is on even when the technician never typed it. The
      # quote itself stays out of Retrieve: a whole table row pulls in every
      # passage that lists the same terminals and crowds the evidence budget.
      def retrieval_text(session, raw_question, now: Time.current, correlation_id: nil, episode: nil, resumed_question: nil,
                         photo_labels: nil, scope_uris: nil, diagnostic_terms: nil)
        ordered = ordered_turns(session, raw_question, now, correlation_id)
        return Retrieval.new(text: "", included: [], omitted: [], current_truncated: false) if ordered.empty?

        omitted_state = []
        if session.is_a?(FieldCases::TurnContext)
          state_order = current_case_state(ordered, episode)
          unless state_order.equal?(ordered)
            omitted_state = ordered.drop(1).map do |row|
              { "correlation_id" => row["correlation_id"], "chars" => row["text"].length, "reason" => "current_state_projection" }
            end
            ordered = state_order
          end
        end
        ordered.first["text"] = resumed_question if resumed_question.present?
        ordered = omit_rejected_context(ordered, episode)
        if diagnostic_terms.present?
          focused = [ ordered.first["text"], diagnostic_terms ].join(SEPARATOR)
          ordered.first["text"] = focused if focused.length <= FollowupQueryRewriter::MAX_COMPOSED_CHARS
        end
        reference = photo_reference(session, episode, photo_labels, scope_uris)
        result = compose_retrieval(ordered, reference)
        result.with(omitted: result.omitted + omitted_state)
      end

      def retrieval_trace(retrieval)
        {
          "text" => retrieval.text.to_s,
          "included" => retrieval.included,
          "omitted" => retrieval.omitted,
          "current_truncated" => retrieval.current_truncated == true,
          "photo_reference" => retrieval.photo_reference
        }.compact
      end

      # Ledger passages keep the number of their first citation. Fresh chunks
      # that are not already in the ledger take the following numbers. A retired
      # number stays a gap so it cannot name a different passage.
      def sources(session, episode_id, fresh_chunks, scope_uris: nil, viewer_account: nil)
        state = episode_state(read_state(session), episode_id)
        fresh = Array(fresh_chunks)
        align(state, fresh, scope_uris: scope_uris, viewer_account: viewer_account)
      end

      # A check can reuse only published passages linked to its document and
      # page. Authorize them again under the current focus and equipment.
      def review_sources(session, episode, identity:, scope_uris:, viewer_account:, review_part_id: nil)
        question = AnswerContract.open_review_question(episode, review_part_id)
        targets = Array(question&.dig("targets")).filter_map do |target|
          uri = KbDocument.canonical_source(target["document_key"])
          page = target["page"].to_s.delete_suffix(".0")
          [ uri, page ] if uri && page.present?
        end
        return if targets.empty?

        candidates = sources(session, episode.episode_id, [], scope_uris: scope_uris, viewer_account: viewer_account).select do |chunk|
          uri = KbDocument.canonical_source(chunk.dig(:metadata, "original_source_uri"))
          page = page_of(chunk).to_s.delete_suffix(".0")
          chunk[:case_provenance] == PROVENANCE && !gap?(chunk) && targets.include?([ uri, page ])
        end
        return if candidates.empty?

        scoped = DocumentIdentityScope.apply(candidates, identity, focus_uris: scope_uris, viewer_account: viewer_account)
        compatible_review_slots(scoped.chunks).presence
      end

      def compatible_review_slots(chunks)
        numbered = chunks.select { |chunk| chunk[:identity_applicability] == "compatible" }.index_by { |chunk| chunk.fetch(:case_number) }
        (1..numbered.keys.max.to_i).map { |number| numbered.fetch(number) { gap_chunk(number) } }
      end

      # Identities of the passages the ledger delivers on every turn of this
      # episode. A fresh chunk with the same identity is not a second copy:
      # align() gives it the ledger number.
      def ledger_identities(session, episode_id)
        episode_state(read_state(session), episode_id)["sources"].map { |row|
          [ row["location_uri"].to_s, row["sha256"].to_s ]
        }.to_set
      end

      # The first `size` reranked chunks the case has not delivered yet. A
      # passage the ledger already sends takes no slot: cutting at the count
      # let it displace the next passage, which is the one this turn adds.
      def fresh_window(chunks, size, delivered)
        return chunks.first(size) if delivered.blank?

        fresh = 0
        chunks.select { |chunk| delivered.include?(identity_of(chunk)) || (fresh += 1) <= size }
      end

      def identity_of(chunk)
        [ uri_of(chunk), digest(text_of(chunk)) ]
      end

      def marker_numbers(session, episode_id)
        episode_state(read_state(session), episode_id)["sources"].map { |row| row["n"].to_i }
      end

      def column_revision(state)
        normalize(state)["revision"]
      end

      # outcome "abstained" keeps the passages and still advances the revision,
      # so a second writer that read the previous snapshot cannot commit.
      # A different episode_id starts from an empty passage list and keeps the
      # column revision as the optimistic token.
      # quotes are the publication gate's matches ({"text", "source"}). A
      # quote is kept on its cited source only while the published text still
      # contains it.
      def record(state:, episode_id:, chunks:, published_text:, correlation_id:, outcome:, quotes: nil)
        stored = normalize(state)
        origin = stored["revision"]
        working = if episode_id.present? && stored["episode_id"] == episode_id.to_s
          stored.deep_dup
        else
          empty_state(episode_id).merge("revision" => origin)
        end
        if outcome.to_s == "abstained"
          working["revision"] = origin + 1
          return Recorded.new(state: working, history_text: nil, ledger_full: working["ledger_full"] == true, unresolved: [])
        end

        unresolved = []
        marker_sequence(published_text).each do |number|
          next if working["sources"].any? { |row| row["n"].to_i == number }

          chunk = chunks[number - 1]
          if chunk.nil? || gap?(chunk)
            unresolved << number
            next
          end

          entry = entry_for(chunk, number, correlation_id)
          if room_for?(working, entry)
            working["sources"] << entry
          else
            working["ledger_full"] = true
            working["retired"] = (Array(working["retired"]) + [ number ]).uniq.sort
            unresolved << number
          end
        end
        working["revision"] = origin + 1
        keep_quotes(working, quotes, published_text)
        kept = working["sources"].map { |row| row["n"].to_i }
        Recorded.new(
          state: working,
          history_text: history_copy(published_text, kept),
          ledger_full: working["ledger_full"] == true,
          unresolved: unresolved
        )
      end

      def episode_id_of(episode)
        return nil if episode.nil?
        return episode.episode_id if episode.respond_to?(:episode_id)

        episode["episode_id"] || episode[:episode_id] if episode.is_a?(Hash)
      end

      def technician_text(message)
        return "" unless message.is_a?(Hash)

        message["full_content"].presence || message["content"].to_s
      end

      def gap?(chunk)
        value(chunk, :case_gap) == true
      end

      def number_of(chunk, index = nil)
        number = value(chunk, :case_number)
        return number.to_i unless number.nil?
        return nil if index.nil?

        index + 1
      end

      def text_of(chunk)
        value(chunk, :content).to_s
      end

      def digest(text)
        Digest::SHA256.hexdigest(text.to_s)
      end

      private

      def current_case_state(turns, episode)
        parsed = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
        return turns if parsed.blank?

        current = turns.first
        current_text = current["text"]
        units = [ parsed.goal&.dig("text"), SessionContextBuilder.companion_identity(parsed) ]
        units.concat(parsed.observations.pluck("text"))
        units.compact_blank!
        return turns if units.empty?

        # Past raw reports are preserved in field_turns. Only the current
        # state and the current question participate in the case search.
        seen = [ current_text ]
        state = units.filter_map do |unit|
          next if seen.any? { |text| ObservationText.covered_by?(text, unit) }

          seen << unit
          { "text" => unit, "correlation_id" => parsed.observations.find { |row| row["text"] == unit }&.dig("correlation_id") }
        end
        [ current, *state ]
      end

      # The technician's literal message stays in history. Only the search
      # drops clauses with a rejected referent, keeping unrelated observations.
      def omit_rejected_context(turns, episode)
        parsed = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
        current, *history = turns
        referent = CompanionSequence.referent_context(current["text"], parsed)
        rejected = Array(parsed&.rejected).filter_map { |row| row["value"].presence }
        if rejected.empty?
          return turns if referent.blank? || turns.any? { |row| ObservationText.covered_by?(row["text"], referent) }

          return [ current.merge("text" => [ current["text"], referent ].join(SEPARATOR)), *history ]
        end

        terms = rejected.map { |value| Regexp.escape(value) }.join("|")
        pattern = /(?<![[:alnum:]])(?:#{terms})(?![[:alnum:]+])/i
        scrub_negation = ->(text) { text.gsub(/[,;]?\s+no\s+(?:#{terms})(?![[:alnum:]+])/i, "") }
        current_text = scrub_negation.call(current["text"])
        current_text = [ current_text, referent ].compact.join(SEPARATOR)
        [ current.merge("text" => current_text), *history.filter_map { |row|
          text = scrub_negation.call(row["text"]).split(/(?<=[.!?])\s+/).reject { |part| part.match?(pattern) }.join(" ")
          row.merge("text" => text) if text.present?
        } ]
      end

      def keep_quotes(working, quotes, published_text)
        text = published_text.to_s
        rows = working["sources"].index_by { |row| row["n"].to_i }
        Array(quotes).each do |quote|
          next unless quote.is_a?(Hash)

          quoted = (quote["text"] || quote[:text]).to_s
          row = rows[(quote["source"] || quote[:source]).to_i]
          next if row.nil? || quoted.strip.empty? || quoted.length > MAX_QUOTE_CHARS || text.exclude?(quoted)

          kept = Array(row["quotes"]).reject { |item| item["text"] == quoted }
          kept << { "text" => quoted, "rev" => working["revision"] }
          row["quotes"] = kept.last(MAX_SOURCE_QUOTES)
        end
      end

      # Newest published quote, in this episode and focus, that names a label
      # of the accepted photo reading. A label the technician rejected does not
      # count. The quote is manual text; the label is only what links it.
      def photo_reference(session, episode, photo_labels, scope_uris)
        labels = Array(photo_labels).map { |label| label.to_s.squish }.compact_blank.uniq
        return nil if labels.empty?

        parsed = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
        rejected = Array(parsed&.rejected).filter_map { |row| row["value"].to_s.squish.presence }
        labels.reject! { |label| rejected.any? { |value| value.casecmp?(label) } }
        return nil if labels.empty?

        allowed = Array(scope_uris).filter_map { |uri| KbDocument.canonical_source(uri) }.to_set
        best = first = nil
        episode_state(read_state(session), episode_id_of(episode))["sources"].each do |row|
          next if allowed.any? && allowed.exclude?(KbDocument.canonical_source(row.dig("metadata", "original_source_uri")))

          Array(row["quotes"]).each do |quote|
            named = labels.select { |label| names_label?(quote["text"], label) }
            next if named.empty?

            first = { "n" => row["n"], "rev" => quote["rev"] } if first.nil? || first["rev"] > quote["rev"]
            next if best && best["rev"] > quote["rev"]

            best = { "text" => quote["text"], "n" => row["n"], "labels" => named, "rev" => quote["rev"] }
          end
        end
        return nil unless best

        # The technician's turns already reach the first source that named the
        # label; a later source naming it is reached only through its row.
        best["new_source"] = true if best["n"] != first["n"]
        best.except("rev")
      end

      def names_label?(text, label)
        text.to_s.match?(/(?<![[:alnum:]])#{Regexp.escape(label)}(?![[:alnum:]+])/i)
      end

      def compose_retrieval(ordered, reference = nil)
        limit = FollowupQueryRewriter::MAX_COMPOSED_CHARS
        current = ordered.first
        return truncated_current(current, ordered.drop(1), limit) if current["text"].length > limit

        carried = reference && (reference["new_source"] ? reference["text"] : reference["labels"].join(" "))
        reference = carried = nil if carried && current["text"].length + SEPARATOR.length + carried.length > limit
        included = []
        omitted = []
        parts = []
        used = 0
        ordered.each do |turn|
          text = turn["text"]
          extra = parts.empty? ? 0 : SEPARATOR.length
          if used + extra + text.length <= limit
            parts << text
            used += extra + text.length
            included << { "correlation_id" => turn["correlation_id"], "chars" => text.length, "truncated" => false }
          else
            omitted << { "correlation_id" => turn["correlation_id"], "chars" => text.length, "reason" => "budget" }
          end
          next unless carried && turn.equal?(current)

          parts << carried
          used += SEPARATOR.length + carried.length
        end
        Retrieval.new(text: parts.join(SEPARATOR), included: included, omitted: omitted, current_truncated: false,
          photo_reference: reference)
      end

      def truncated_current(current, others, limit)
        full = current["text"]
        text = full[0, limit]
        omitted = [ {
          "correlation_id" => current["correlation_id"],
          "chars" => full.length - text.length,
          "reason" => "current_over_limit"
        } ]
        others.each do |turn|
          omitted << {
            "correlation_id" => turn["correlation_id"],
            "chars" => turn["text"].length,
            "reason" => "current_over_limit"
          }
        end
        Retrieval.new(
          text: text,
          included: [ {
            "correlation_id" => current["correlation_id"],
            "chars" => text.length,
            "total_chars" => full.length,
            "truncated" => true
          } ],
          omitted: omitted,
          current_truncated: true
        )
      end

      def ordered_turns(session, raw_question, now, correlation_id)
        turns = user_turns(session, now)
        current = select_current(turns, raw_question, correlation_id)
        if current.nil?
          text = raw_question.to_s
          return [] if text.blank?

          current = { "correlation_id" => correlation_id.to_s, "text" => text, "synthetic" => true }
        else
          current = prefer_original(current, raw_question)
        end
        first = turns.first
        rest = turns.reverse.reject { |turn| same_turn?(turn, current) || same_turn?(turn, first) }
        list = []
        list << current if current["text"].present?
        list << first if first && !same_turn?(first, current)
        rest.each { |turn| list << turn }
        list
      end

      def prefer_original(current, raw_question)
        original = raw_question.to_s
        stored = current["text"].to_s
        return current if original.blank? || original.length <= stored.length
        return current.merge("text" => original) if original.start_with?(stored)

        prefix = stored.sub(/(?:\.{3}|…)\z/, "")
        return current if prefix.empty? || prefix == stored
        return current unless original.start_with?(prefix)

        current.merge("text" => original)
      end

      def select_current(turns, raw_question, correlation_id)
        if correlation_id.present?
          found = turns.find { |turn| turn["correlation_id"] == correlation_id.to_s }
          return found if found
        end
        needle = raw_question.to_s.strip
        return nil if needle.empty?

        turns.reverse.find { |turn| turn["text"].strip == needle }
      end

      def user_turns(session, now)
        return [] unless session.respond_to?(:conversation_history)

        cutoff = session.episode_history_cutoff(now) if session.respond_to?(:episode_history_cutoff)
        Array(session.conversation_history).filter_map do |message|
          next unless message.is_a?(Hash) && message["role"].to_s == "user"

          ts = parse_time(message["ts"])
          next unless ConversationSession.history_time_in_window?(ts, cutoff, now)

          text = technician_text(message)
          next if text.strip.empty?

          { "correlation_id" => message["correlation_id"].to_s, "text" => text }
        end
      end

      def same_turn?(left, right)
        return false if left.nil? || right.nil?
        return true if left.equal?(right)

        left_id = left["correlation_id"].to_s
        right_id = right["correlation_id"].to_s
        left_id.present? && left_id == right_id
      end

      def align(state, fresh_chunks, scope_uris:, viewer_account:)
        sources = state["sources"]
        retired = state["retired"]
        max_number = [ sources.map { |row| row["n"].to_i }.max.to_i, retired.max.to_i ].max
        slots = Array.new(max_number)
        history_chunks = scoped_ledger(sources, fresh_chunks, scope_uris, viewer_account)
        sources.zip(history_chunks).each do |row, chunk|
          number = row["n"].to_i
          slots[number - 1] = chunk || gap_chunk(number) if number.positive?
        end
        retired.each do |number|
          slots[number - 1] ||= gap_chunk(number) if number.positive?
        end
        slots.map!.with_index { |slot, index| slot || gap_chunk(index + 1) } if max_number.positive?
        known = history_chunks.compact.map { |chunk| [ uri_of(chunk), chunk.fetch(:chunk_sha256) ] }
        next_number = max_number
        fresh_chunks.each do |chunk|
          next if gap?(chunk)

          identity = [ uri_of(chunk), digest(text_of(chunk)) ]
          next if known.include?(identity)

          next_number += 1
          known << identity
          slots << annotate(chunk, next_number, "fresh")
        end
        slots
      end

      def scoped_ledger(rows, fresh, scope_uris, viewer_account)
        fresh_index = fresh.index_by { |chunk| [ uri_of(chunk), digest(text_of(chunk)) ] }
        if scope_uris.nil?
          return rows.map do |row|
            fresh_match = fresh_index[[ row["location_uri"], row["sha256"] ]]
            fresh_match = nil if DocumentIdentityScope.reference_only_chunk?(fresh_match)
            ledger_chunk(row, fresh_match)
          end
        end

        allowed = Array(scope_uris).filter_map { |uri| KbDocument.canonical_source(uri) }.to_set
        candidates = rows.map do |row|
          fresh_match = fresh_index[[ row["location_uri"], row["sha256"] ]]
          chunk = ledger_chunk(row, fresh_match)
          next if DocumentIdentityScope.reference_only_chunk?(chunk)
          uri = KbDocument.canonical_source(chunk.dig(:metadata, "original_source_uri"))
          next if uri.nil? || (allowed.any? && allowed.exclude?(uri))

          chunk
        end
        authorized = KnowledgeScopePolicy.partition_evidence(candidates.compact, viewer_account: viewer_account)
          .select(&:authorized?).map(&:chunk).to_set
        candidates.map { |chunk| chunk if authorized.include?(chunk) }
      end

      def ledger_chunk(row, fresh = nil)
        metadata = row.fetch("metadata", {}).merge(source_metadata(fresh))
        metadata["page_number"] = row["page"] unless row["page"].nil?
        filename = File.basename(row["location_uri"].to_s)
        metadata["original_filename"] ||= filename if filename.present? && filename != "." && filename != "/"
        {
          content: row["text"].to_s,
          location_uri: row["location_uri"].to_s,
          metadata: metadata,
          chunk_sha256: row["sha256"].to_s,
          case_number: row["n"].to_i,
          case_origin: "ledger",
          identity_applicability: value(fresh, :identity_applicability),
          case_provenance: row["provenance"].to_s
        }
      end

      def gap_chunk(number)
        {
          content: "",
          case_gap: true,
          case_number: number,
          case_origin: "retired",
          identity_applicability: "reference_only"
        }
      end

      def annotate(chunk, number, origin)
        copy = chunk.dup
        copy[:case_number] = number
        copy[:case_origin] = origin
        copy[:chunk_sha256] = digest(text_of(copy))
        copy
      end

      def entry_for(chunk, number, correlation_id)
        original = text_of(chunk)
        # Store the passage shown to the generator and keep the full chunk digest
        # to match a later Retrieve of the same passage.
        text = DocumentIdentityScope.omit_terminal_evidence_records(original)
        {
          "n" => number,
          "location_uri" => uri_of(chunk),
          "page" => page_of(chunk),
          "metadata" => source_metadata(chunk),
          "sha256" => digest(original),
          "text" => text,
          "first_cid" => correlation_id.to_s,
          "provenance" => PROVENANCE
        }
      end

      def room_for?(state, entry)
        return false if state["ledger_full"] == true
        return false if state["sources"].size >= MAX_PASSAGES

        used = state["sources"].sum { |row| row["text"].to_s.length }
        used + entry["text"].to_s.length <= MAX_PASSAGE_CHARS
      end

      def history_copy(text, kept)
        kept_numbers = kept.index_with(true)
        text.to_s.gsub(MARKER) { |marker| kept_numbers[Regexp.last_match(1).to_i] ? marker : "" }
      end

      def marker_sequence(text)
        seen = []
        text.to_s.scan(MARKER) do
          number = Regexp.last_match(1).to_i
          seen << number unless seen.include?(number)
        end
        seen
      end

      def episode_state(state, episode_id)
        normalized = normalize(state)
        return empty_state(episode_id) if episode_id.blank? || normalized["episode_id"] != episode_id.to_s

        normalized
      end

      def empty_state(episode_id)
        {
          "episode_id" => episode_id.to_s,
          "revision" => 0,
          "ledger_full" => false,
          "retired" => [],
          "sources" => []
        }
      end

      def read_state(session)
        return {} unless session.respond_to?(:case_evidence)

        session.case_evidence
      end

      def normalize(state)
        raw = state.is_a?(Hash) ? state.deep_stringify_keys : {}
        {
          "episode_id" => raw["episode_id"].to_s,
          "revision" => raw["revision"].to_i,
          "ledger_full" => raw["ledger_full"] == true,
          "retired" => Array(raw["retired"]).map(&:to_i).select(&:positive?).uniq.sort,
          "sources" => Array(raw["sources"]).filter_map { |row| source_row(row) }
        }
      end

      def source_row(row)
        return nil unless row.is_a?(Hash)

        item = row.deep_stringify_keys
        number = item["n"].to_i
        return nil if number < 1

        row = {
          "n" => number,
          "location_uri" => item["location_uri"].to_s,
          "page" => item.key?("page") ? item["page"] : nil,
          "metadata" => source_metadata(item),
          "sha256" => item["sha256"].to_s,
          "text" => item["text"].to_s,
          "first_cid" => item["first_cid"].to_s,
          "provenance" => item["provenance"].to_s
        }
        quotes = Array(item["quotes"]).filter_map do |quote|
          next unless quote.is_a?(Hash) && quote["text"].is_a?(String) && quote["text"].present?

          { "text" => quote["text"].first(MAX_QUOTE_CHARS), "rev" => quote["rev"].to_i }
        end
        row["quotes"] = quotes.last(MAX_SOURCE_QUOTES) if quotes.any?
        row
      end

      def source_metadata(chunk)
        value(chunk, :metadata).to_h.stringify_keys
          .slice("original_source_uri", "original_filename", "canonical_name", "title", "section_identity")
          .transform_values { |value| value.to_s.first(512) }
          .compact_blank
      end

      def page_of(chunk)
        metadata = value(chunk, :metadata)
        return nil unless metadata.respond_to?(:[])

        page = metadata["page_number"]
        page = metadata[:page_number] if page.nil?
        page.presence
      end

      def uri_of(chunk)
        value(chunk, :location_uri).to_s
      end

      def value(chunk, key)
        return nil unless chunk.is_a?(Hash)

        chunk[key] || chunk[key.to_s] || chunk[key.to_sym]
      end

      def parse_time(value)
        return nil if value.blank?

        Time.zone.parse(value.to_s)
      rescue StandardError
        nil
      end
    end
  end
end
