# frozen_string_literal: true

module Rag
  # Parsed, bounded view of conversation_sessions.active_episode.
  # A blank episode is {}. Invalid or expired payloads become blank and never raise.
  class ActiveEpisode
    FACT_KEYS = %w[manufacturer model controller fault_code].freeze
    STATUSES = %w[known unknown_confirmed absent_confirmed].freeze
    SOURCES = %w[user photo catalog].freeze
    PENDING_SUBJECTS = %w[manufacturer model controller fault_code].freeze
    UNKNOWN_CONFIRMED_KEYS = %w[manufacturer model controller].freeze
    ABSENT_CONFIRMED_KEYS = %w[fault_code].freeze
    PHOTO_FACT_KEYS = %w[manufacturer model].freeze

    MAX_GOAL_CHARS = 300
    MAX_VALUE_CHARS = 60
    MAX_IDENTIFIERS = 5
    MAX_IDENTIFIER_CHARS = 30
    MAX_CONFLICTS = 3
    MAX_OBSERVATIONS = 3
    MAX_STORED_OBSERVATIONS = 12
    MAX_OBSERVATION_CHARS = 180
    MAX_CHECKS = 6
    MAX_CHECK_CHARS = 120
    CHECK_STATUSES = %w[done not_done].freeze
    MAX_EXCERPTS = 8
    MAX_REJECTED = 4
    REJECTED_SLOTS = %w[manufacturer model controller fault_code identifier].freeze
    MAX_BYTES = 4096
    FRAME_MAX_BYTES = 4608

    attr_accessor :episode_id, :status, :opened_at, :updated_at, :opened_by,
                  :goal, :facts, :identifiers, :pending_fact, :pending_question, :active_photo, :conflicts,
                  :observations, :checks, :rejected, :excerpts, :qc, :id_seq, :replies, :answer_report,
                  :next_check_note, :frame, :reference_warnings, :prior_faults
    attr_reader :reason

    def initialize
      @facts = {}
      @identifiers = []
      @conflicts = []
      @prior_faults = []
      @observations = []
      @checks = []
      @rejected = []
      @excerpts = []
      @replies = []
      @reference_warnings = []
      @id_seq = { "q" => 0, "p" => 0, "r" => 0 }
      @qc = nil
      @status = "active"
    end

    def self.parse(raw, now: Time.current)
      episode = new
      data = coerce(raw)
      if data == :invalid
        episode.mark("invalid_state")
        return episode
      end
      return episode if data.blank?
      unless data["v"].to_i == 1 && data["episode_id"].present?
        episode.mark("invalid_state")
        return episode
      end

      updated = parse_time(data["updated_at"])
      if updated.nil? || updated < now - ConversationSession::EPISODE_WINDOW
        episode.mark("expired")
        return episode
      end

      episode.episode_id = data["episode_id"].to_s
      episode.status = data["status"].to_s.presence || "active"
      episode.opened_at = data["opened_at"].to_s
      episode.updated_at = data["updated_at"].to_s
      episode.opened_by = data["opened_by"].to_s.presence
      episode.goal = sanitize_goal(data["goal"])
      episode.facts = sanitize_facts(data["facts"])
      episode.identifiers = sanitize_identifiers(data["identifiers"])
      episode.pending_fact = sanitize_pending(data["pending_fact"])
      episode.pending_question = PendingQuestion.coerce_stored(data["pending_question"])
      episode.active_photo = sanitize_photo(data["active_photo"])
      episode.conflicts = sanitize_conflicts(data["conflicts"])
      episode.prior_faults = sanitize_prior_faults(data["prior_faults"])
      episode.observations = sanitize_observations(data["observations"], packed: data["packed_observations"] == true)
      episode.checks = sanitize_checks(data["checks"])
      episode.rejected = sanitize_rejected(data["rejected"])
      episode.excerpts = sanitize_excerpts(data["excerpts"])
      episode.qc = data["qc"].to_i == AnswerContract::VERSION ? AnswerContract::VERSION : nil
      episode.id_seq = sanitize_id_seq(data["id_seq"])
      episode.replies = episode.qc == AnswerContract::VERSION ? sanitize_replies(data["replies"]) : []
      episode.frame = DiagnosticFrame.coerce(data["frame"])
      episode.reference_warnings = sanitize_reference_warnings(data["ref_warned"])
      episode
    end

    def self.max_bytes
      FRAME_MAX_BYTES
    end

    def self.reading_text?(text)
      text.to_s.each_char.any? { |char| char >= "0" && char <= "9" }
    end

    def self.open(correlation_id:, now:, contract: AnswerContract::VERSION)
      episode = new
      episode.episode_id = "ep_#{SecureRandom.hex(8)}"
      episode.status = "active"
      episode.opened_at = now.iso8601
      episode.updated_at = now.iso8601
      episode.opened_by = correlation_id.to_s.presence
      AnswerContract.select!(episode, contract)
      episode
    end

    def blank?
      episode_id.to_s.empty?
    end

    def fork
      copy = self.class.new
      return copy if blank?

      copy.episode_id = episode_id
      copy.status = status
      copy.opened_at = opened_at
      copy.updated_at = updated_at
      copy.opened_by = opened_by
      copy.goal = goal&.deep_dup
      copy.facts = facts.deep_dup
      copy.identifiers = identifiers.deep_dup
      copy.pending_fact = pending_fact&.deep_dup
      copy.pending_question = pending_question&.deep_dup
      copy.active_photo = active_photo&.deep_dup
      copy.conflicts = conflicts.deep_dup
      copy.prior_faults = prior_faults.deep_dup
      copy.observations = observations.deep_dup
      copy.checks = checks.deep_dup
      copy.rejected = rejected.deep_dup
      copy.excerpts = excerpts.deep_dup
      copy.qc = qc
      copy.id_seq = id_seq.deep_dup
      copy.replies = replies.deep_dup
      copy.frame = frame.deep_dup
      copy.reference_warnings = reference_warnings.dup
      copy
    end

    def touch!(now)
      self.updated_at = now.iso8601
    end

    def assign_goal!(text, correlation_id:)
      stripped = text.to_s.strip
      self.goal = {
        "text" => stripped.first(MAX_GOAL_CHARS),
        "correlation_id" => correlation_id.to_s,
        "truncated" => stripped.length > MAX_GOAL_CHARS
      }
    end

    def goal_truncated?
      goal&.fetch("truncated", false) == true
    end

    def clear_goal!
      self.goal = nil
    end

    def write_fact!(key, status:, value: nil, source: "user", correlation_id:, at:)
      fact = {
        "status" => status,
        "source" => source,
        "correlation_id" => correlation_id.to_s,
        "at" => at
      }
      fact["value"] = value.to_s.squish.first(MAX_VALUE_CHARS) if status == "known"
      facts[key.to_s] = fact
    end

    def clear_fact!(key)
      facts.delete(key.to_s)
    end

    def fact(key)
      facts[key.to_s]
    end

    def clear_pending!
      self.pending_fact = nil
      self.pending_question = nil
    end

    def clear_identifiers!
      self.identifiers = []
    end

    def clear_conflicts_for!(fact_key)
      conflicts.reject! { |row| row["fact"] == fact_key.to_s }
    end

    def remember_fact_conflict!(conflict, correlation_id:)
      clear_fact_conflict!(conflict.fetch("fact"))
      conflicts << conflict.merge("correlation_id" => correlation_id.to_s)
      conflicts.shift while conflicts.size > MAX_CONFLICTS
    end

    def clear_fact_conflict!(slot)
      conflicts.reject! { |row| row["fact"] == slot && row.key?("candidate") }
    end

    def remember_prior_fault!(fact)
      history = fact.slice("value", "source", "correlation_id", "at")
      prior_faults << history unless prior_faults.include?(history)
      prior_faults.shift while prior_faults.size > MAX_CONFLICTS
    end

    def append_identifier!(value, correlation_id:, source: "user")
      literal = value.to_s.squish.first(MAX_IDENTIFIER_CHARS)
      return if literal.blank?

      label = DocumentIdentityCatalog.designator_label(literal)
      return if identifiers.any? { |item| DocumentIdentityCatalog.designator_label(item["value"]) == label }

      identifiers << { "value" => literal, "source" => source, "correlation_id" => correlation_id.to_s }
      identifiers.shift while identifiers.size > MAX_IDENTIFIERS
    end

    def upsert_check!(check, correlation_id:)
      item = check.is_a?(Hash) ? check.stringify_keys : {}
      subject = item["subject"].to_s.squish.first(MAX_CHECK_CHARS)
      status = item["status"].to_s
      return if subject.blank? || CHECK_STATUSES.exclude?(status)

      result = item["result"].to_s.squish.first(MAX_CHECK_CHARS).presence
      operation = self.class.sanitize_operation(item["operation"])
      row = { "subject" => subject, "status" => status, "correlation_id" => correlation_id.to_s }
      row["result"] = result if result
      # Derived from the turn by WorkContextReducer. A historical row without
      # it is the check family. It is not a second fact the technician stated.
      row["operation"] = operation if operation
      incoming = ReportedOperation.key(subject, operation)
      index = checks.index { |stored| ReportedOperation.key(stored["subject"], stored["operation"]) == incoming }
      if index
        checks[index] = row
      else
        checks << row
        checks.shift while checks.size > MAX_CHECKS
      end
    end

    # A later turn reported what an earlier turn declared not done. The row
    # takes that report as its subject; declared_cid keeps the turn that had
    # declared it, so the deferral filed with that declaration can be closed.
    def settle_check!(index, result:, correlation_id:)
      row = checks[index]
      return unless row.is_a?(Hash) && row["status"] == "not_done"

      text = result.to_s.squish.first(MAX_CHECK_CHARS)
      return if text.blank?

      checks[index] = row.merge(
        "subject" => text, "status" => "done", "result" => text,
        "correlation_id" => correlation_id.to_s, "declared_cid" => row["correlation_id"].to_s
      )
    end

    # restate keeps a reading the interpreter marked on this turn when an
    # earlier turn stored the same words. The value can repeat after an
    # intervention, so the older row is another moment, not a copy. Only the
    # correlation id tells them apart; a repeat inside one turn is still one
    # row, and a reading keeps at most two rows (the first one and the latest)
    # so a repeated message cannot spend the episode budget. A third turn
    # moves the second row to itself, in place, so stored indexes hold.
    def append_observation!(text, correlation_id:, answers: nil, restate: false)
      literal = text.to_s.squish.first(MAX_OBSERVATION_CHARS)
      return if literal.blank?

      stored_answers = self.class.sanitize_answers(answers)
      label = ObservationText.normalize(literal)
      same = observations.select { |item| ObservationText.normalize(item["text"]) == label }
      restated = restate && same.any? && self.class.reading_text?(literal) &&
        same.none? { |item| item["correlation_id"] == correlation_id.to_s }
      if restated && same.size > 1
        latest = same.last
        latest["correlation_id"] = correlation_id.to_s
        stored_answers ? latest["answers"] = stored_answers : latest.delete("answers")
        return
      end
      if same.any? && !restated
        same.first["answers"] = stored_answers if stored_answers
        return
      end
      return if !restated && ObservationText.redundant?(literal, observations.map { |item| ObservationText.normalize(item["text"]) })

      row = { "text" => literal, "correlation_id" => correlation_id.to_s }
      row["answers"] = stored_answers if stored_answers
      observations << row
      while observations.size > MAX_STORED_OBSERVATIONS
        index = observation_eviction_index || 0
        observations.delete_at(index)
      end
    end

    def observation_eviction_index(rows = observations)
      goal_text = goal.is_a?(Hash) ? goal["text"].to_s : ""
      candidates = rows.each_index.reject do |index|
        ObservationText.covered_by?(goal_text, rows[index]["text"])
      end
      reading_eviction_index(candidates, rows)
    end

    # A redundant copy yields even when the goal covers it. Among the rest,
    # an observation that is not a reading yields before a reading.
    def reading_eviction_index(candidates, rows)
      redundant = rows.each_index.find { |index| covered_observation?(index, rows) }
      return redundant if redundant

      plain = candidates.find { |index| !self.class.reading_text?(rows[index]["text"]) }
      plain || candidates.first
    end

    def covered_observation?(index, rows = observations)
      row = rows.fetch(index)
      return false if row["correlation_id"].blank?

      rows.each_with_index.any? do |other, other_index|
        other_index != index && other["correlation_id"] == row["correlation_id"] &&
          other["answers"] == row["answers"] && other["text"].length > row["text"].length &&
          ObservationText.covered_by?(other["text"], row["text"])
      end
    end

    def clear_observations!
      self.observations = []
    end

    # A sentence this turn did not index. It is not an observation and not a
    # fact. The oldest rows leave first.
    def append_excerpts!(rows)
      self.excerpts = self.class.send(:sanitize_excerpts, Array(excerpts) + Array(rows))
    end

    def append_rejected!(slot, value)
      key = slot.to_s
      literal = value.to_s.squish.first(MAX_VALUE_CHARS)
      return if literal.blank? || REJECTED_SLOTS.exclude?(key)

      label = FollowupQueryRewriter.normalize_label(literal)
      rejected.reject! { |item| item["slot"] == key && FollowupQueryRewriter.normalize_label(item["value"]) == label }
      rejected << { "slot" => key, "value" => literal }
      rejected.shift while rejected.size > MAX_REJECTED
    end

    def delete_rejected!(slot, value)
      label = FollowupQueryRewriter.normalize_label(value)
      rejected.reject! { |item|
        item["slot"] == slot.to_s && FollowupQueryRewriter.normalize_label(item["value"]) == label
      }
    end

    def add_conflict!(fact:, user:, photo:, correlation_id:)
      conflicts.reject! { |row| row["fact"] == fact.to_s }
      conflicts << {
        "fact" => fact.to_s,
        "user" => user.to_s,
        "photo" => photo.to_s,
        "correlation_id" => correlation_id.to_s
      }
      conflicts.shift while conflicts.size > MAX_CONFLICTS
    end

    def to_h
      return {} if blank?

      payload = serial_hash
      payload.compact!
      shrink_to_budget!(payload)
      payload
    end

    def serial_hash
      {
        "v" => 1,
        "episode_id" => episode_id,
        "status" => status.presence || "active",
        "opened_at" => opened_at,
        "updated_at" => updated_at,
        "opened_by" => opened_by,
        "goal" => goal,
        "facts" => facts,
        "identifiers" => identifiers,
        "pending_fact" => pending_fact,
        "pending_question" => pending_question,
        "active_photo" => active_photo,
        "conflicts" => conflicts,
        "prior_faults" => prior_faults.presence,
        "observations" => observations.presence,
        "checks" => checks.presence,
        "excerpts" => excerpts.presence,
        "rejected" => rejected.presence,
        "qc" => (qc == AnswerContract::VERSION ? AnswerContract::VERSION : nil),
        "id_seq" => (qc == AnswerContract::VERSION ? id_seq : nil),
        "replies" => (qc == AnswerContract::VERSION ? replies.presence : nil),
        "ref_warned" => reference_warnings.presence
      }.tap { |payload|
        payload["frame"] = frame if frame.present?
      }
    end

    def self.coerce(raw)
      case raw
      when nil then {}
      when Hash then raw.deep_stringify_keys
      when String
        return {} if raw.strip.empty?

        parsed = JSON.parse(raw)
        return :invalid unless parsed.is_a?(Hash)

        parsed.deep_stringify_keys
      else
        :invalid
      end
    rescue JSON::ParserError, TypeError
      :invalid
    end
    private_class_method :coerce

    def self.parse_time(value)
      return nil if value.blank?

      Time.zone.parse(value.to_s)
    rescue StandardError
      nil
    end
    private_class_method :parse_time

    def self.sanitize_goal(raw)
      return nil unless raw.is_a?(Hash)

      text = raw["text"].to_s
      return nil if text.blank?

      {
        "text" => text.first(MAX_GOAL_CHARS),
        "correlation_id" => raw["correlation_id"].to_s,
        "truncated" => raw["truncated"] == true || text.length > MAX_GOAL_CHARS
      }
    end
    private_class_method :sanitize_goal

    def self.sanitize_facts(raw)
      return {} unless raw.is_a?(Hash)

      raw.each_with_object({}) do |(key, fact), kept|
        key = key.to_s
        next unless FACT_KEYS.include?(key)
        next unless fact.is_a?(Hash)

        fact = fact.stringify_keys
        status = fact["status"].to_s
        source = fact["source"].to_s
        next unless STATUSES.include?(status) && SOURCES.include?(source)
        next if status == "unknown_confirmed" && UNKNOWN_CONFIRMED_KEYS.exclude?(key)
        next if status == "absent_confirmed" && ABSENT_CONFIRMED_KEYS.exclude?(key)
        next if source == "photo" && PHOTO_FACT_KEYS.exclude?(key)

        cleaned = {
          "status" => status,
          "source" => source,
          "correlation_id" => fact["correlation_id"].to_s,
          "at" => fact["at"].to_s
        }
        if status == "known"
          value = fact["value"].to_s.squish.first(MAX_VALUE_CHARS)
          next if value.blank?

          cleaned["value"] = value
        end
        kept[key] = cleaned
      end
    end
    private_class_method :sanitize_facts

    def self.sanitize_identifiers(raw)
      return [] unless raw.is_a?(Array)

      kept = []
      seen = {}
      raw.each do |item|
        next unless item.is_a?(Hash)

        item = item.stringify_keys
        value = item["value"].to_s.squish.first(MAX_IDENTIFIER_CHARS)
        next if value.blank?

        label = DocumentIdentityCatalog.designator_label(value)
        next if seen[label]

        seen[label] = true
        kept << { "value" => value, "source" => item["source"].to_s.presence || "user", "correlation_id" => item["correlation_id"].to_s }
      end
      kept.last(MAX_IDENTIFIERS)
    end
    private_class_method :sanitize_identifiers

    def self.sanitize_pending(raw)
      return nil unless raw.is_a?(Hash)

      subject = raw["subject"].to_s
      return nil unless PENDING_SUBJECTS.include?(subject)

      { "subject" => subject, "correlation_id" => raw["correlation_id"].to_s }
    end
    private_class_method :sanitize_pending

    def self.sanitize_photo(raw)
      return nil unless raw.is_a?(Hash)

      photo = {}
      photo["field_photo_id"] = raw["field_photo_id"] if raw["field_photo_id"].present?
      photo["sha256"] = raw["sha256"].to_s if raw["sha256"].present?
      photo["correlation_id"] = raw["correlation_id"].to_s if raw["correlation_id"].present?
      photo.presence
    end
    private_class_method :sanitize_photo

    def self.sanitize_excerpts(raw)
      return [] unless raw.is_a?(Array)

      raw.filter_map { |item|
        next unless item.is_a?(Hash)

        text = item["text"].to_s.strip
        start = item["a"]
        finish = item["b"]
        next if text.blank?
        next unless start.is_a?(Integer) && finish.is_a?(Integer) && start >= 0 && finish >= start
        next unless item["source"].to_s == "turn_excerpt"

        {
          "text" => text,
          "cid" => item["cid"].to_s,
          "a" => start,
          "b" => finish,
          "source" => "turn_excerpt"
        }
      }.last(MAX_EXCERPTS)
    end
    private_class_method :sanitize_excerpts

    def self.sanitize_observations(raw, packed: false)
      return [] unless raw.is_a?(Array)

      correlation_id = nil
      raw.filter_map { |item|
        unless item.is_a?(Hash)
          correlation_id = nil
          next
        end

        correlation_id = item["correlation_id"].to_s unless packed && !item.key?("correlation_id")

        text = item["text"].to_s.squish.first(MAX_OBSERVATION_CHARS)
        next if text.blank?

        row = { "text" => text, "correlation_id" => correlation_id.to_s }
        answers = sanitize_answers(item["answers"])
        row["answers"] = answers if answers
        row
      }.last(MAX_STORED_OBSERVATIONS)
    end
    private_class_method :sanitize_observations

    def self.sanitize_answers(raw)
      return nil unless raw.is_a?(Hash)

      code = raw["r"].to_s
      question = raw["q"].to_s.squish.first(240)
      targets = Array(raw["t"]).filter_map { |item| answer_target(item) }.first(2)
      # An explicit unknown that cannot be tied to a published question stays.
      # It does not borrow that question's targets.
      return { "r" => "unknown" } if question.blank? && code == "unknown" && targets.empty?
      return nil if question.blank? || targets.empty?

      answers = { "q" => question, "t" => targets }
      about = raw["about"].to_s.squish.first(MAX_OBSERVATION_CHARS)
      answers["about"] = about if about.present?
      if raw["aspect"].to_s == "scope" && about.present?
        answers["aspect"] = "scope"
      else
        code = raw["r"].to_s
        answers["r"] = code if %w[yes no unknown].include?(code)
      end
      answers["contract"] = "ref" if raw["contract"].to_s == "ref"
      answers
    end

    def self.answer_target(raw)
      data = raw.is_a?(Hash) ? raw.stringify_keys : { "item" => raw }
      text = data["item"].to_s.squish.first(160)
      return nil if text.blank?

      {
        "item" => text,
        "document_key" => data["document_key"].to_s.first(240),
        "filename" => data["filename"].to_s.first(180),
        "page" => data["page"].to_s.first(12)
      }
    end

    def self.sanitize_reference_warnings(raw)
      Array(raw).filter_map { |token|
        text = token.to_s
        text if warning_token?(text)
      }.uniq.last(4)
    end

    def self.warning_token?(text)
      return false unless text.length == 8

      text.each_char.all? { |char| (char >= "0" && char <= "9") || (char >= "a" && char <= "f") }
    end

    def self.sanitize_id_seq(raw)
      base = { "q" => 0, "p" => 0, "r" => 0 }
      return base unless raw.is_a?(Hash)

      raw.each do |key, value|
        name = key.to_s
        next unless base.key?(name)

        number = value.to_i
        base[name] = number if number >= 0 && number < AnswerContract::ID_LIMIT
      end
      base
    end

    def self.sanitize_replies(raw)
      return [] unless raw.is_a?(Array)

      raw.filter_map { |item|
        next unless item.is_a?(Hash)

        item = item.stringify_keys
        id = item["id"].to_s
        qid = item["q"].to_s
        pid = item["p"].to_s
        state = item["state"].to_s
        cid = item["cid"].to_s
        next unless id.match?(/\Ar\d+\z/) && qid.match?(/\Aq\d+\z/) && pid.match?(/\Ap\d+\z/)
        next unless AnswerContract::CONTEXTUAL_STATES.include?(state) && cid.present?

        reply = { "id" => id, "q" => qid, "p" => pid, "state" => state, "cid" => cid }
        if item.key?("a") || item.key?("b")
          start = item["a"]
          finish = item["b"]
          next unless start.is_a?(Integer) && finish.is_a?(Integer)
          next unless start >= 0 && finish >= start

          reply["a"] = start
          reply["b"] = finish
        end
        if item.key?("sp")
          spans = AnswerContract.stored_spans(item["sp"])
          next unless reply.key?("a") && spans
          next if spans.any? { |source,| source == "photo" } && !state.in?(%w[complete partial])

          reply["sp"] = spans
        end
        if item["src"] == "photo" && state != "deferred"
          next unless reply.key?("a") && state.in?(%w[complete partial])

          reply["src"] = "photo"
        end
        referenced = Array(item["of"]).select { |ref| ref.is_a?(String) && ref.match?(/\Ar\d+\z/) }
        reply["of"] = referenced if referenced.any?
        reply["purpose"] = item["purpose"] if PendingQuestion::PURPOSES.include?(item["purpose"])
        asked = item["asked_cid"]
        reply["asked_cid"] = asked if reply["purpose"] && asked.is_a?(String) && asked.length.between?(1, 100)
        verified = item["verified_cid"]
        if state == "complete" && reply["purpose"] == "diagnostic" && verified.is_a?(String) && verified.length.between?(1, 100)
          reply["verified_cid"] = verified
          details = Array(item["unverified"]).grep(String).map { |text| text.squish.first(MAX_OBSERVATION_CHARS) }.compact_blank
          reply["unverified"] = details.first(PriorDiagnosticTest::MAX_UNVERIFIED) if details.any?
        end
        if state == "obsolete"
          reason = item["why"]&.to_s&.squish
          next unless reply["purpose"] == "diagnostic" && reason.present? && reason.length <= TurnPerception::MAX_MISSING_CHARS && reply.key?("a")

          reply["why"] = reason
        end
        if state == "deferred"
          why = item["why"]
          next unless reply["purpose"] == "diagnostic" && reply["asked_cid"] && why.is_a?(String) && why.present? &&
            why.length <= PendingQuestion::MAX_WHY_CHARS

          case item["src"]
          when "manual"
            next unless item["doc"].is_a?(String) && item["doc"].present? && item["doc"].length <= 240 &&
              item["page"].is_a?(String) && item["page"].present? && item["page"].length <= 12

            reply.merge!(item.slice("doc", "page"))
          when "status"
            next unless why == AnswerContract::CLEARED_STATUS

            text = item["text"].to_s.squish.first(240)
            reply["text"] = text if text.present?
          when "technician", "photo"
            next unless reply.key?("a") && reply["b"] > reply["a"]
            if item["src"] == "photo"
              next unless item["photo_cid"].is_a?(String) && item["photo_cid"].length.between?(1, 100)

              reply["photo_cid"] = item["photo_cid"]
            end
          else
            next
          end
          reply.merge!(item.slice("src", "why"))
        end
        targets = Array(item["t"]).filter_map { |row| PendingQuestion.documented_target(row) }.first(2)
        reply["t"] = targets if targets.any?
        reply
      }
    end

    def self.sanitize_rejected(raw)
      return [] unless raw.is_a?(Array)

      raw.filter_map { |item|
        next unless item.is_a?(Hash)

        item = item.stringify_keys
        slot = item["slot"].to_s
        value = item["value"].to_s.squish.first(MAX_VALUE_CHARS)
        next if value.blank? || REJECTED_SLOTS.exclude?(slot)

        { "slot" => slot, "value" => value }
      }.last(MAX_REJECTED)
    end
    private_class_method :sanitize_rejected

    def self.budget_refused?(payload, limit: nil)
      JSON.generate(payload).bytesize > (limit || max_bytes)
    end

    # A lossless storage form for a full working episode. The question and
    # literal observations keep the same text, subjects and turn provenance.
    def self.compact_work_payload(payload)
      compact = payload.dup
      if payload["pending_question"]
        compact["pending_question"] = PendingQuestion.storage_form(payload["pending_question"])
      end
      if payload["observations"]
        previous = nil
        compact["observations"] = payload["observations"].map do |row|
          current = row["correlation_id"]
          if current.present? && current == previous
            compact["packed_observations"] = true
            row.except("correlation_id")
          else
            previous = current
            row
          end
        end
      end
      compact
    end

    def self.sanitize_operation(raw)
      families = Array(raw).map(&:to_s) & ReportedOperation::ACTS.keys
      families.presence
    end

    def self.sanitize_checks(raw)
      return [] unless raw.is_a?(Array)

      raw.filter_map { |item|
        next unless item.is_a?(Hash)

        item = item.stringify_keys
        subject = item["subject"].to_s.squish.first(MAX_CHECK_CHARS)
        status = item["status"].to_s
        next if subject.blank? || CHECK_STATUSES.exclude?(status)

        row = { "subject" => subject, "status" => status, "correlation_id" => item["correlation_id"].to_s }
        result = item["result"].to_s.squish.first(MAX_CHECK_CHARS).presence
        row["result"] = result if result
        operation = sanitize_operation(item["operation"])
        row["operation"] = operation if operation
        row["declared_cid"] = item["declared_cid"].to_s if status == "done" && item["declared_cid"].present?
        row
      }.last(MAX_CHECKS)
    end
    private_class_method :sanitize_checks

    def self.sanitize_conflicts(raw)
      return [] unless raw.is_a?(Array)

      raw.filter_map { |item|
        next unless item.is_a?(Hash)

        item = item.stringify_keys
        fact = item["fact"].to_s
        next unless FACT_KEYS.include?(fact)

        if item.key?("candidate")
          existing = item["existing"].to_s.squish.first(MAX_VALUE_CHARS)
          candidate = item["candidate"].to_s.squish.first(MAX_VALUE_CHARS)
          next if existing.blank? || candidate.blank?

          next { "fact" => fact, "existing" => existing, "candidate" => candidate, "correlation_id" => item["correlation_id"].to_s }
        end

        {
          "fact" => fact,
          "user" => item["user"].to_s,
          "photo" => item["photo"].to_s,
          "correlation_id" => item["correlation_id"].to_s
        }
      }.last(MAX_CONFLICTS)
    end
    private_class_method :sanitize_conflicts

    def self.sanitize_prior_faults(raw)
      Array(raw).filter_map do |item|
        next unless item.is_a?(Hash)

        value = item["value"].to_s.squish.first(MAX_VALUE_CHARS)
        next if value.blank? || SOURCES.exclude?(item["source"])

        {
          "value" => value, "source" => item["source"], "correlation_id" => item["correlation_id"].to_s,
          "at" => item["at"].to_s
        }
      end.last(MAX_CONFLICTS)
    end
    private_class_method :sanitize_prior_faults

    def mark(reason)
      @reason = reason
    end

    def shrink_to_budget!(payload)
      limit = self.class.max_bytes
      return if json_bytes(payload) <= limit

      current_check_cid = payload["observations"]&.last&.dig("correlation_id").presence || payload["checks"]&.last&.dig("correlation_id")
      drop_list(payload, "excerpts", limit)
      return if json_bytes(payload) <= limit

      compact = self.class.compact_work_payload(payload)
      return payload.replace(compact) if json_bytes(compact) <= limit

      payload["conflicts"] = []
      drop_list(payload, "prior_faults", limit)
      return if json_bytes(payload) <= limit

      drop_matching_observations(payload, limit) { |rows| redundant_observation_index(rows) }
      return if json_bytes(payload) <= limit

      drop_checks(payload, limit, status: "done", preserving: current_check_cid)
      return if json_bytes(payload) <= limit

      drop_checks(payload, limit, status: "not_done", preserving: current_check_cid)
      return if json_bytes(payload) <= limit

      drop_matching_observations(payload, limit) { |rows|
        rows.index { |row| !self.class.reading_text?(row["text"]) }
      }
      return if json_bytes(payload) <= limit

      drop_movable_identifiers(payload, limit)
      return if json_bytes(payload) <= limit

      drop_checks(payload, limit, status: "done")
      return if json_bytes(payload) <= limit

      drop_checks(payload, limit, status: "not_done")
    end

    # A check with a result also lives in the observations and the
    # replies. A check declared not done is the only record that something
    # was never verified, and nothing else rebuilds it. Over budget, the
    # oldest done check goes first. Keep the latest report’s checks while
    # there are still earlier checks or observations that can be compacted.
    def drop_checks(payload, limit, status:, preserving: nil)
      stored = payload["checks"]
      return unless stored.is_a?(Array)

      while stored.any? && json_bytes(payload) > limit
        index = stored.index do |row|
          row.is_a?(Hash) && row["status"].to_s == status && (preserving.nil? || row["correlation_id"] != preserving)
        end
        break if index.nil?

        stored.delete_at(index)
      end
      payload.delete("checks") if stored.empty?
    end

    def drop_list(payload, key, limit)
      stored = payload[key]
      return unless stored.is_a?(Array)

      stored.shift while stored.any? && json_bytes(payload) > limit
      payload.delete(key) if stored.empty?
    end

    def drop_matching_observations(payload, limit)
      stored = payload["observations"]
      return unless stored.is_a?(Array)

      while stored.any? && json_bytes(payload) > limit
        index = yield(stored)
        break if index.nil?

        stored.delete_at(index)
      end
      payload.delete("observations") if stored.empty?
    end

    def redundant_observation_index(rows)
      rows.each_index.find { |index| covered_observation?(index, rows) }
    end

    def drop_movable_identifiers(payload, limit)
      identifiers = payload["identifiers"]
      return unless identifiers.is_a?(Array)

      # A designator the technician stated stays. Other identifiers, and the
      # fields dropped above, are the bounded context that yields first.
      movable = identifiers.reject { |row| self.class.equipment_identifier?(row["value"]) }
      movable.each do |row|
        break if json_bytes(payload) <= limit

        index = identifiers.index(row)
        identifiers.delete_at(index) if index
      end
    end

    def self.equipment_identifier?(value)
      tokens = value.to_s.scan(/[\p{L}\d][\p{L}\d\-]*/)
      return false if tokens.empty? || tokens.any? { |token| token.match?(/\A\d+\z/) }

      TechnicalReferentResolver.designator_only?(value)
    end

    def json_bytes(payload)
      JSON.generate(payload).bytesize
    end
  end
end
