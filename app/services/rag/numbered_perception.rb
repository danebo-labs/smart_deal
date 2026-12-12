# frozen_string_literal: true

module Rag
  # Validates each field independently before handing accepted evidence to the
  # existing perception and answer contract.
  class NumberedPerception
    EQUIPMENT_SLOTS = %w[manufacturer model controller].freeze
    ANSWER_REVIEW_REFERENCE = /
      \b(?:
        (?:respuesta|recomendaci[oó]n|indicaci[oó]n)\s+(?:anterior|previa|contradictoria)|
        (?:previous|last|earlier|contradictory)\s+(?:answer|recommendation|instruction)|
        (?:te|se)\s+contradic(?:es|e|iste)|you\s+contradict(?:ed)?\s+yourself|
        primero\s+(?:(?:me|usted)\s+)?(?:dice|dijo|dijiste|indica|indic[oó]|indicaste|recomienda|recomend[oó])\b.+\b(?:luego|despu[eé]s)|
        first\s+you\s+(?:said|say|recommended)\b.+\bthen
      )\b
    /ixm.freeze
    ANSWER_REVIEW_REQUEST = /
      \b(?:aclar\w*|explic\w*|revis\w*|resolv\w*|confirm\w*|clarify|explain|review|resolve|
        (?:cu[aá]l|qu[eé])[^?¿.!;]{0,35}\brecomiend\w*|
        (?:what|which)[^?¿.!;]{0,35}\brecommend\w*)\b
    /ix.freeze

    attr_reader :errors, :field_drops, :payload, :replies, :diagnosis, :superseded_observations, :settled_checks, :grounded_faults,
                :identity_candidates, :review_part_id

    def initialize(raw, spans:, episode:, turn:, explicit_case: false, photo_context: nil)
      @spans = spans
      @episode = episode
      @turn = turn
      @explicit_case = explicit_case
      @photo_context = photo_context
      @errors = []
      @field_drops = []
      @properties = TurnPerception.tool_schema(contextual: true, review_check: true).fetch(:properties).stringify_keys
      @raw = raw.is_a?(Hash) ? raw.deep_stringify_keys : {}
      (@raw.keys - @properties.keys).each { |key| reject(key, "not_in_schema") }
      @replies = read_replies
      @diagnosis = read_diagnosis
      target = read_target
      @identity_readings = []
      @grounded_faults = []
      @identity_candidates = []
      identities = single_fault_reading(read_identities)
      selected_observations = read_observations
      checks = read_checks
      if @diagnosis&.trial_outcomes.present?
        outcomes = @diagnosis.trial_outcomes.reject do |text|
          @diagnosis.trial_outcomes.any? { |other| other.length > text.length && TurnPerception.locate(text, other)["status"] == "located" }
        end
        checks = checks.reject do |row|
          row["status"] == "done" && outcomes.any? { |text| TurnPerception.locate(row["result"], text)["status"] == "located" }
        end
        checks.concat(outcomes.map { |text| { "subject" => text, "result" => text, "status" => "done" } })
      end
      promote_reported_unknowns!(@replies, checks)
      remember_readings!(selected_observations, checks)
      recover_omitted_statements!(selected_observations)
      observations = selected_observations.values
      @superseded_observations = read_supersedes(selected_observations)
      @settled_checks = read_settled_checks
      @replies += reconcile_declared_gaps
      evidence_index = read_field("new_work_evidence")
      evidence = technician_span(evidence_index, "new_work_evidence")&.text if evidence_index && evidence_index != -1
      move = read_move(target: target, identities: identities, observations: observations, checks: checks, evidence: evidence)
      target = nil unless move == "unclear"
      target ||= "referent" if move == "unclear" && @raw["move"].in?(%w[review_answer review_check])
      if move.in?(%w[review_answer review_check]) && @diagnosis && @diagnosis.status != "undetermined"
        @diagnosis = DiagnosticTurn.new("undetermined", nil, nil, nil, @diagnosis.search, indexed: true, code_focus: @diagnosis.code_focus?)
      end
      @payload = {
        "move" => move,
        "assertions" => identities,
        "observations" => observations,
        "clarification_target" => target,
        "new_work_evidence" => evidence,
        "checks" => checks
      }
    end

    def preserve_symptom(previous)
      invalid = errors.any? { |entry| entry["field"].start_with?("symptom") }
      previously_valid = previous.errors.none? { |entry| entry["field"].start_with?("symptom") }
      return unless invalid && previously_valid && previous.diagnosis

      prior = previous.diagnosis
      @diagnosis = DiagnosticTurn.new(
        prior.status, prior.symptom, prior.test, prior.objective,
        diagnosis&.search || prior.search, indexed: true, prior_test: diagnosis&.prior_test,
        verification_question: prior.verification_question, verification_span: prior.verification_span,
        trial_outcomes: prior.trial_outcomes, trial_complete: prior.trial_complete?,
        code_focus: diagnosis ? diagnosis.code_focus? : prior.code_focus?
      )
    end

    def preserve_check_statuses(previous)
      # Repair can add evidence, but it must keep the validated status for unchanged evidence.
      prior_by_evidence = previous.payload.fetch("checks").group_by { |check| check.values_at("subject", "result") }
      payload.fetch("checks").each do |check|
        next if diagnosis&.trial_outcomes&.include?(check["result"])

        prior = prior_by_evidence[check.values_at("subject", "result")]
        next unless prior

        statuses = prior.pluck("status").uniq
        check["status"] = statuses.first if statuses.one?
      end
    end

    def record_rejections(perception)
      @field_drops.concat(perception.field_rejections.map do |entry|
        entry.merge("field" => entry.fetch("field").sub(/\Aassertions/, "identities"))
      end)
      self
    end

    private

    def read_move(target:, identities:, observations:, checks:, evidence:)
      move = read_field("move")
      case move
      when "answer_pending"
        return move if replies.any?

        drop("move", "answer_pending_without_reply")
      when "correct"
        return move if identities.any? { |item| item["act"] == "negate" } && identities.any? { |item| item["act"] == "assert" }

        drop("move", "correct_without_identity_pair")
        remember_uncertain_correction(identities)
        identities.select! do |item|
          item["act"] == "mention" || unresolved_identity_candidate?(item)
        end
      when "new_work"
        return move if !@explicit_case || evidence

        drop("move", "new_work_without_evidence")
        return "follow_up"
      when "review_answer", "review_check"
        return "answer_pending" if answered_pending?
        return "report" if checks.any? || replies.any? || (observations.any? && move == "review_answer")
        if move == "review_check" && (@settled_checks.any? || identities.any? { |item| item["act"] != "mention" })
          return "report"
        end
        return diagnostic_review_move(move) unless move == "review_check"

        return review_check_move
      when "unclear"
        # The same turn holds an accepted reply on the open check, backed by the
        # technician's own fragment. That is not an ambiguous referent: the
        # route would clarify and publish the pending again.
        if target == "referent" && answered_pending?
          drop("move", "unclear_with_accepted_reply")
          return "answer_pending"
        end
        if target == "referent" && observations.empty? && checks.empty? && replies.empty? &&
            @turn.to_s.match?(ANSWER_REVIEW_REFERENCE) && @turn.to_s.match?(ANSWER_REVIEW_REQUEST)
          recovered = diagnostic_review_move
          if recovered == "review_answer"
            drop("move", "explicit_answer_review")
            return recovered
          end
        end
        return move if target
      when "meta"
        if answered_pending?
          drop("move", "meta_with_bound_reply")
          return "answer_pending"
        end

        identity_evidence = identities.any? { |item| item["act"] != "mention" }
        symptom_evidence = @diagnosis && @diagnosis.status != "undetermined"
        # code_focus says the turn is about the reported code: technical content.
        code_evidence = @diagnosis&.code_focus? && @episode&.fact("fault_code")&.dig("status") == "known"
        if observations.empty? && checks.empty? && replies.empty? && @settled_checks.empty? && !identity_evidence && !symptom_evidence &&
            !code_evidence
          return move
        end

        reason = observations.any? || checks.any? ? "meta_with_observations_or_checks" : "meta_with_technical_evidence"
        drop("move", reason)
      else
        return move if move
      end
      "report"
    end

    def unresolved_identity_candidate?(item)
      return false unless item["act"] == "assert" && ActiveEpisode::FACT_KEYS.include?(item["slot_hint"])

      @episode&.fact(item["slot_hint"])&.dig("status") == "known"
    end

    def remember_uncertain_correction(identities)
      assertions = identities.select { |item| item["act"] == "assert" }.pluck("slot_hint")
      uncertain = identities.select { |item| assertions.exclude?(item["slot_hint"]) && competing_literal?(item) }
      @identity_candidates = uncertain.map { |item| { "fact" => item["slot_hint"], "candidate" => item["span"] } }
      reject("move", "correction_roles_unresolved") if uncertain.any? { |item| item["act"] == "negate" }
    end

    def competing_literal?(item)
      return false unless ActiveEpisode::FACT_KEYS.include?(item["slot_hint"])

      known = @episode&.fact(item["slot_hint"])
      known&.dig("status") == "known" && TurnPerception.orthographic_fold(known.fetch("value")) !=
        TurnPerception.orthographic_fold(item.fetch("span"))
    end

    def review_check_move
      move = diagnostic_review_move("review_check")
      return move unless move == "review_check"

      parts = AnswerContract.open_parts(@episode)
      @review_part_id = parts.one? ? parts.first.fetch("id") : selected_review_part_id(parts)
      return move if @review_part_id

      drop("move", "ambiguous_open_checks")
      "unclear"
    end

    # The interpreter names the check and points at a span of this message.
    # Ruby only accepts a part that is still open and a span the technician wrote.
    def selected_review_part_id(parts)
      selection = @raw["review_part"]
      return unless selection.is_a?(Hash)
      chosen = parts.find { |part| part["id"] == selection["part_id"] }
      return unless chosen

      span = technician_span(selection["span"], "review_part.span")
      return unless span && names_part?(span.text, chosen, parts - [ chosen ])

      selection["part_id"]
    end

    # "¿Dónde mido eso?" points at no check in particular. The span has to
    # carry a word of the chosen check that the other open checks do not use.
    def names_part?(text, chosen, others)
      own = part_words(chosen["text"]) - others.flat_map { |part| part_words(part["text"]) }
      (part_words(text) & own).any?
    end

    def part_words(text)
      TurnPerception.orthographic_fold(text.to_s).scan(/[[:alnum:]]{4,}/)
    end

    def diagnostic_review_move(move = "review_answer")
      question = @episode&.pending_question
      return "follow_up" unless question&.dig("type") == "documented_context"
      return "follow_up" if AnswerContract.open_parts(@episode).empty?

      return "unclear" if question["purpose"] == "safety"

      question["purpose"] == "diagnostic" ? move : "follow_up"
    end

    def answered_pending?
      replies.any? do |reply|
        %w[complete partial unknown].include?(reply["state"]) &&
          Array(reply["indexed_spans"]).any? { |span| span.source == "technician" }
      end
    end

    def read_identities
      read_list("identities") do |item, index|
        evidence = (@identity_evidence ||= IdentityEvidence.new(@turn))
        matches = evidence.matches(item.fetch("span"))
        whole = matches.select(&:whole)
        if whole.empty?
          remember_identity_reading(matches.first) if item["act"] == "assert"
          remember_unmatched_evidence(item)
          drop("identities[#{index}].span", matches.empty? ? "not_literal" : "incomplete_identifier")
          next
        end

        match = whole.find { |hit| @turn[hit.start...hit.finish] == item["span"] } || whole.first
        literal = @turn[match.start...match.finish]
        promoted = promote_reported_fault?(item, match)
        (@promoted_faults ||= []) << literal if promoted
        item = item.merge("act" => "assert") if promoted
        remember_identity_reading(match) if item["act"] == "assert" && EQUIPMENT_SLOTS.exclude?(item["slot_hint"])
        identity = item.except("fault_evidence_span").merge("span" => literal)
        if item.key?("fault_evidence_span") && !@spans[item["fault_evidence_span"]]
          reject("identities[#{index}].fault_evidence_span", "invalid_fault_evidence_span")
        end
        fault_evidence = supplied_fault_evidence?(item, whole, literal)
        photo_label = item.values_at("act", "slot_hint") == [ "assert", "fault_code" ] && !fault_evidence &&
          unconfirmed_photo_label?(literal)
        if item["act"] == "assert" && item["slot_hint"].in?([ nil, "fault_code" ]) && (fault_evidence || promoted) && !photo_label
          @grounded_faults << literal
        end
        if item["act"] == "assert" && item["slot_hint"].blank? && fault_evidence
          identity.merge("slot_hint" => "fault_code")
        elsif photo_label
          drop("identities[#{index}].slot_hint", "photo_label_without_fault_evidence")
          identity.merge("act" => "mention", "slot_hint" => nil)
        else
          identity
        end
      end
    end

    # A turn reports one fault. A display can show it with more than one
    # label (a group and a number under it, a code and its detail), and each
    # manual names those levels its own way or has none. The fault is the
    # first label the interpreter itself asserted, else the first one the
    # technician's statement promoted. A different label read with it stays
    # in the turn as a mention and travels in the technician's own words.
    def single_fault_reading(identities)
      faults = identities.each_index.select { |index| identities[index].values_at("act", "slot_hint") == %w[assert fault_code] }
      return identities if faults.size < 2

      promoted = Array(@promoted_faults)
      primary = faults.find { |index| promoted.exclude?(identities[index]["span"]) } || faults.first
      label = FollowupQueryRewriter.normalize_label(identities[primary]["span"])
      identities.each_with_index.map do |item, index|
        next item unless faults.include?(index) && index != primary
        next item if same_fault_label?(label, FollowupQueryRewriter.normalize_label(item["span"]))

        @grounded_faults.delete(item["span"])
        drop("identities[#{index}].act", "accompanying_fault_label")
        item.merge("act" => "mention")
      end
    end

    # «falla 103» and «103» write the same code.
    def same_fault_label?(left, right)
      left == right || " #{left} ".include?(" #{right} ") || " #{right} ".include?(" #{left} ")
    end

    def unconfirmed_photo_label?(span)
      photo = @photo_context&.to_prompt
      return false if photo.nil? || photo["target_visible"] == true || photo["relevance_to_goal"] == "unrelated"

      label = TurnPerception.orthographic_fold(span.unicode_normalize(:nfc))
      Array(photo["visible_text"]).any? do |line|
        TurnPerception.orthographic_fold(line.unicode_normalize(:nfc)).split.include?(label)
      end
    end

    def supplied_fault_evidence?(item, matches, literal)
      evidence = @spans[item["fault_evidence_span"]]
      evidence&.source == "technician" && evidence.text != literal && matches.any? { |match| match.within?(evidence) }
    end

    def read_target
      target = read_field("clarification_target")
      error = TurnPerception.clarification_failure({ "move" => @raw["move"], "clarification_target" => target })
      return target unless error

      if error == "unclear_without_target" || (error == "clarification_target_not_null" && @raw["move"].in?(%w[review_answer review_check]))
        drop("clarification_target", error)
      else
        reject("clarification_target", error)
      end
      nil
    end

    def read_diagnosis
      search = read_list("search").map(&:squish).reject(&:empty?).join(" ").first(DiagnosticTurn::MAX_OBJECTIVE).presence
      prior_test = read_prior_test if @raw.key?("prior_test")
      code_focus = @raw["code_focus"] == true
      raw = @raw["symptom"]
      unless shape?(raw, @properties.fetch("symptom"))
        reject("symptom", "invalid_shape")
        if search || prior_test || code_focus
          return DiagnosticTurn.new("undetermined", nil, nil, nil, search, indexed: true, prior_test: prior_test, code_focus: code_focus)
        end
        return
      end

      status = raw["status"]
      symptom = technician_span(raw["symptom_span"], "symptom.symptom_span") unless raw["symptom_span"] == -1
      test = technician_span(raw["test_span"], "symptom.test_span") unless raw["test_span"] == -1
      case status
      when "cleared_in_test"
        shared_report = symptom && test && symptom.text == test.text && raw["trial_complete"] == true &&
          shared_trial_evidence?(raw, symptom)
        if !symptom || !test || (symptom.text == test.text && !shared_report)
          reject("symptom", "distinct_technician_spans_required")
          status = "undetermined"
        end
      when "persists"
        unless symptom
          reject("symptom", "symptom_span_required")
          status = "undetermined"
        end
      when "undetermined"
        reject("symptom", "undetermined_with_evidence") if symptom || test
      end

      verification = raw["verification"]
      complete_reply = raw["trial_complete"] == true && @episode.pending_question&.dig("purpose") == "diagnostic" &&
        @replies.any? { |reply| reply["state"] == "complete" && reply["source"] != "photo" }
      # trial_complete states that no primary result is unclear; a
      # verification beside it contradicts that reading and does not reopen
      # the trial. The dropped question stays in the trace.
      if status == "cleared_in_test" && verification && raw["trial_complete"] == true && !complete_reply
        drop("symptom.verification", "verification_on_complete_trial")
      elsif status == "cleared_in_test" && verification && !complete_reply
        ambiguous = technician_span(verification["span"], "symptom.verification.span", max_chars: ActiveEpisode::MAX_CHECK_CHARS)
        question = verification["question"].squish.presence if ambiguous
      end
      trial_outcomes = []
      if status == "cleared_in_test"
        outcomes = Array(raw["outcomes"]).filter_map do |index|
          technician_span(index, "symptom.outcomes", max_chars: ActiveEpisode::MAX_CHECK_CHARS)
        end
        outcomes |= [ symptom ] if shared_report
        outcomes = [ symptom ] if outcomes.empty? && complete_reply
        trial_outcomes = outcomes.map(&:text).uniq
        if raw["trial_complete"] && outcomes.any? &&
            outcomes.none? { |outcome| symptom.start < outcome.finish && outcome.start < symptom.finish }
          reject("symptom", "trial_symptom_not_in_outcomes")
          status = "undetermined"
          trial_outcomes = []
        end
      end
      DiagnosticTurn.new(status, (symptom&.text unless status == "undetermined"),
        (test&.text unless status == "undetermined"), nil, search, indexed: true, prior_test: prior_test,
        verification_question: question, verification_span: ambiguous&.text, trial_outcomes: trial_outcomes, trial_complete: raw["trial_complete"] == true,
        code_focus: code_focus)
    end

    # A complete report can put the trial and its result in the same
    # sentence. Require a separately grounded completed check before treating
    # that one span as both, rather than inferring a trial from one result.
    def shared_trial_evidence?(raw, symptom)
      outcomes = Array(raw["outcomes"]).filter_map { |index| @spans[index] }
      # A completed check whose result is that span is grounded by its own
      # clause: «cambié el contacto y hice 10 viajes sin fallas» reports the
      # intervention apart from the trial that verified it.
      results = Array(@raw["checks"]).flat_map do |row|
        next [] unless row.is_a?(Hash) && row["status"] == "done"
        result = @spans[row["result_span"]]
        [ result, (@spans[row["span"]] if result && result == symptom) ]
      end.compact
      selected = (outcomes | results).select { |span| span.source == "technician" }
      selected.include?(symptom) && selected.any? { |span| span.finish <= symptom.start || symptom.finish <= span.start }
    end

    def read_prior_test
      raw = read_field("prior_test")
      return unless raw

      result = PriorDiagnosticTest.bind(@episode, raw, replies)
      drop("prior_test", "unbound_prior_test") unless result
      result
    end

    def technician_span(index, field, max_chars: nil)
      span = @spans[index]
      return reject(field, "invalid_technician_span") unless span&.source == "technician"
      return reject(field, "span_over_length") if max_chars && span.text.length > max_chars

      span
    end

    def read_observations
      read_list("observations") do |id, index|
        span = technician_span(id, "observations[#{index}]")
        [ id, span.text ] if span
      end.to_h
    end

    # A reading is a stated outcome the interpreter already marked: a complete
    # or partial reply, a check result span, or an assert that is not an
    # equipment slot. The numbered fragment that carries it is stored even
    # when observations listed other fragments. Shrink still drops what does
    # not fit, in the existing order.
    def remember_readings!(selected, checks)
      accepted_reply_spans.each { |span| remember_text!(selected, span.text) }
      Array(checks).each { |check| remember_text!(selected, check["result"]) }
      @identity_readings.each { |text| remember_text!(selected, text) }
    end

    def remember_text!(selected, text)
      literal = text.to_s
      return if literal.blank? || literal.length > ActiveEpisode::MAX_OBSERVATION_CHARS
      return if selected.value?(literal)

      key = -1
      key -= 1 while selected.key?(key)
      selected[key] = literal
    end

    def accepted_reply_spans
      @replies.flat_map do |reply|
        next [] unless %w[complete partial].include?(reply["state"])

        Array(reply["indexed_spans"]).select { |span| span.source == "technician" }
      end
    end

    # A mixed report can leave out one short statement that is not a question,
    # a code, or a declared check. An empty list, a pause, a review, and a
    # change of job stay as the interpreter sent them.
    def recover_omitted_statements!(selected)
      return unless selected.any? && @raw["move"].in?(%w[report follow_up answer_pending])

      chosen = selected.values
      Array(@spans.sentences).each do |span|
        next unless span.source == "technician"

        text = span.text
        next if text.length < TurnPerception::MIN_OBSERVATION_CHARS
        next if text.length > ActiveEpisode::MAX_CHECK_CHARS
        next if text.include?("?") || text.include?("¿")
        next if text.match?(TurnPerception::NOT_DONE_SPAN)
        next if text.each_char.any? { |char| TurnSpans.digit?(char) }
        next if chosen.any? { |kept| kept.include?(text) || text.include?(kept) }

        remember_text!(selected, text)
        chosen << text
      end
    end

    def remember_identity_reading(match)
      return unless match

      span = carrying_span(match)
      @identity_readings << span.text if span
    end

    # A fault the technician reported, which the interpreter marked only as a
    # mention. The carrying clause is a statement, so the written code is the
    # fault. A question or a hedge stays a mention. Replacing a different
    # stored code takes an assertion with fault evidence, never a mention.
    def promote_reported_fault?(item, match)
      return false unless item["act"] == "mention" && item["slot_hint"] == "fault_code"

      stored = @episode&.fact("fault_code")
      literal = @turn[match.start...match.finish].to_s
      if stored&.dig("status") == "known" &&
          FollowupQueryRewriter.normalize_label(stored["value"]) != FollowupQueryRewriter.normalize_label(literal)
        return false
      end

      text = carrying_span(match)&.text.to_s
      return false if text.blank? || text.include?("?") || text.include?("¿")
      return false if text.match?(TurnPerception::IDENTITY_HEDGE)

      true
    end

    # The proposed token is not in the turn. Keep the clause the interpreter
    # pointed at, with the technician's spelling, and do not store the rewrite.
    def remember_unmatched_evidence(item)
      return unless item["act"] == "assert" || item["slot_hint"] == "fault_code"

      span = @spans[item["fault_evidence_span"]]
      return unless span&.source == "technician"

      text = span.text.dup
      text.chop! while text[-1] && TurnSpans::TRAILING_DELIMITER.include?(text[-1])
      text = text.rstrip
      return if text.blank? || @identity_readings.include?(text)

      @identity_readings << text
    end

    def carrying_span(match)
      shortest = nil
      index = 0
      while (span = @spans[index])
        if span.source == "technician" && match.within?(span) && (shortest.nil? || span.text.length < shortest.text.length)
          shortest = span
        end
        index += 1
      end
      shortest
    end

    def read_supersedes(observations)
      return [] unless @raw.key?("supersedes")

      read_list("supersedes") do |row, index|
        field = "supersedes[#{index}]"
        next drop("#{field}.span", "observation_span_not_selected") unless observations.key?(row["span"])

        prior_index = row.fetch("prior")
        prior = @episode.observations[prior_index] if prior_index >= 0
        next drop("#{field}.prior", "prior_observation_out_of_range") unless prior

        prior
      end.uniq
    end

    # A verification an earlier turn declared not done, which this message
    # reports. The interpreter names the stored row by its index in
    # declared_checks and the fragment that carries the result.
    def read_settled_checks
      return [] unless @raw.key?("settled_checks")

      read_list("settled_checks") do |row, index|
        field = "settled_checks[#{index}]"
        span = technician_span(row["span"], "#{field}.span", max_chars: ActiveEpisode::MAX_CHECK_CHARS)
        next unless span

        prior = @episode.checks[row["prior"]] if row["prior"] >= 0
        next drop("#{field}.prior", "prior_check_out_of_range") unless prior.is_a?(Hash) && prior["status"] == "not_done"

        (@settled_spans ||= {})[row["prior"]] = span
        { "prior" => row["prior"], "result" => span.text }
      end.uniq { |row| row["prior"] }
    end

    # An answer can leave a part partial because the technician declared one
    # datum not done in the same message. When this message reports every datum
    # declared with that answer, nothing is missing from the part any more, even
    # if the interpreter only settled the checks and sent no reply. The link is
    # structural: the reply and the declared checks share the correlation id of
    # the message that made the part partial. Only diagnostic parts are
    # completed here, a safety check keeps waiting for its own answer, and a
    # reply the interpreter did send for the part is never overridden.
    def reconcile_declared_gaps
      question = @episode.pending_question
      return [] unless @settled_spans.present? && question.is_a?(Hash)
      return [] unless PendingQuestion.purpose_for_followup(question["purpose"]) == "diagnostic"

      answered = @replies.pluck("part_id")
      AnswerContract.open_parts(@episode).filter_map do |part|
        next if answered.include?(part["id"])

        current = AnswerContract.current_replies(@episode, part["id"])
        next unless current.size == 1 && current.first["state"] == "partial"

        declared = declared_check_indexes(current.first["cid"])
        next if declared.empty? || (declared - @settled_spans.keys).any?

        evidence = @settled_spans.values_at(*declared).uniq
        { "question_id" => question.fetch("id"), "part_id" => part["id"], "state" => "complete",
          "quote" => evidence.first.text, "indexed_spans" => evidence }
      end
    end

    def declared_check_indexes(correlation_id)
      @episode.checks.each_index.select do |index|
        row = @episode.checks[index]
        row.is_a?(Hash) && row["status"] == "not_done" && row["correlation_id"] == correlation_id
      end
    end

    def read_checks
      schema = @properties.fetch("checks").fetch(:items)
      read_list("checks", validate_items: false) do |row, index|
        field = "checks[#{index}]"
        next reject(field, "invalid_shape") unless row.is_a?(Hash) && shape?(row.merge("result_span" => -1), schema)

        subject = technician_span(row["span"], "#{field}.span", max_chars: ActiveEpisode::MAX_CHECK_CHARS)
        result_id = row["result_span"]
        result = if !result_id.is_a?(Integer)
          reject("#{field}.result_span", "invalid_shape")
        elsif result_id != -1
          technician_span(result_id, "#{field}.result_span", max_chars: ActiveEpisode::MAX_CHECK_CHARS)
        end
        next unless subject

        { "subject" => subject.text, "status" => row["status"], "result" => result&.text }
      end
    end

    def read_replies
      fit_missing_notes
      parts = AnswerContract.open_parts(@episode).index_by { |part| part["id"] }
      seen = Set.new
      read_list("replies").filter_map.with_index do |row, index|
        field = "replies[#{index}]"
        part = parts[row["part_id"]]
        next reject(field, "unknown_part") unless part
        next reject(field, "repeated_part") if seen.include?(row["part_id"])

        evidence = row["spans"].map { |id| @spans[id] }
        if row["state"] == "obsolete"
          retired = retire_reply(field, row, evidence)
          seen.add(row["part_id"]) if retired
          next retired
        end
        if row["state"] == "unanswered"
          reject(field, "unanswered_with_evidence") if evidence.any?
          next
        end
        next reject(field, "invalid_span") if evidence.empty? || evidence.any?(&:nil?)

        reason = AnswerContract.indexed_evidence_failure(part, row["state"], evidence)
        next reject(field, reason) if reason

        seen.add(row["part_id"])
        state = row["state"]
        # Naming another source, without the value the part asks for, is not a
        # partial result. The unknown reply keeps the absence, not the offer.
        if state == "partial" && row["blocks_intervention"] && row["next_question"].present? &&
            evidence.none? { |span| span.text.to_s.each_char.any? { |char| TurnSpans.digit?(char) } }
          state = "unknown"
          asked = FollowupQuestion.content_words(row["next_question"])
          absence = evidence.select { |span| (asked & FollowupQuestion.content_words(span.text)).empty? }
          evidence = [ absence.max_by { |span| span.text.length } ] if absence.any?
        end
        first = evidence.find { |span| span.source == "technician" } || evidence.first
        followup = state.in?(%w[complete partial]) ||
          (state == "unknown" && PendingQuestion.purpose_for_followup(@episode.pending_question["purpose"]) == "diagnostic")
        {
          "question_id" => @episode.pending_question.fetch("id"),
          "part_id" => row["part_id"], "state" => state,
          "quote" => first.text, "indexed_spans" => evidence.uniq,
          "source" => ("photo" if first.source == "photo"),
          "next_question" => (row["next_question"] if followup),
          "blocks_intervention" => (true if followup && row["blocks_intervention"]),
          "missing" => row["missing"].join(", ").first(TurnPerception::MAX_MISSING_CHARS).presence
        }.compact
      end
    end

    def fit_missing_notes
      rows = @raw["replies"]
      return unless rows.is_a?(Array)

      rows.each_with_index do |row, index|
        next unless row.is_a?(Hash) && row["missing"].is_a?(Array)

        row["missing"] = row["missing"].map do |note|
          next note unless note.is_a?(String) && note.length > TurnPerception::MAX_MISSING_CHARS

          drop("replies[#{index}].missing", "missing_over_cap")
          note.squish.first(TurnPerception::MAX_MISSING_CHARS)
        end
      end
    end

    def retire_reply(field, row, evidence)
      technician = evidence.compact.select { |span| span.source == "technician" }
      if evidence.empty? || evidence.any?(&:nil?) || technician.size != evidence.compact.size
        return drop("#{field}.spans", "obsolete_without_fragment")
      end
      unless PendingQuestion.purpose_for_followup(@episode.pending_question&.dig("purpose")) == "diagnostic"
        return drop(field, "obsolete_not_diagnostic")
      end

      reason = row["reason"].to_s.squish
      return drop("#{field}.reason", "obsolete_without_reason") if reason.blank?

      first = technician.first
      {
        "question_id" => @episode.pending_question.fetch("id"),
        "part_id" => row["part_id"], "state" => "obsolete",
        "quote" => first.text, "indexed_spans" => technician.uniq,
        "reason" => reason,
        "next_question" => row["next_question"],
        "blocks_intervention" => row["blocks_intervention"]
      }
    end

    def read_field(field)
      return @raw[field] if @raw.key?(field) && shape?(@raw[field], @properties.fetch(field))

      reject(field, "invalid_shape")
    end

    def read_list(field, validate_items: true)
      value = @raw[field]
      unless value.is_a?(Array)
        reject(field, "invalid_shape")
        return []
      end

      schema = @properties.fetch(field)
      limit = schema.fetch(:maxItems)
      reject(field, "too_many_items") if value.size > limit
      value.first(limit).filter_map.with_index do |item, index|
        next reject("#{field}[#{index}]", "invalid_shape") if validate_items && !shape?(item, schema.fetch(:items))

        block_given? ? yield(item, index) : item
      end
    end

    def shape?(value, schema)
      return false if schema[:enum] && schema[:enum].exclude?(value)

      Array(schema[:type]).any? do |type|
        case type
        when "null" then value.nil?
        when "boolean" then value == true || value == false
        when "integer" then value.is_a?(Integer)
        when "string" then value.is_a?(String) && (!schema[:maxLength] || value.length <= schema[:maxLength])
        when "array"
          value.is_a?(Array) && value.size <= schema.fetch(:maxItems) &&
            value.all? { |item| shape?(item, schema.fetch(:items)) }
        when "object"
          next false unless value.is_a?(Hash)

          properties = schema.fetch(:properties).stringify_keys
          (value.keys - properties.keys).empty? && (schema.fetch(:required) - value.keys).empty? &&
            value.all? { |key, item| shape?(item, properties.fetch(key)) }
        end
      end
    end

    # Unknown means the requested source was not available. Promote it only
    # when every fragment it cites is a result this turn already reported.
    # A reply that also cites the missing reference stays unknown.
    def promote_reported_unknowns!(replies, checks)
      done = reported_result_spans(checks)
      replies.each do |reply|
        next unless reply["state"] == "unknown" && reported_datum?(reply, done)

        reply["state"] = "complete"
        reply.delete("missing")
        reply.delete("next_question")
        reply.delete("blocks_intervention")
        drop("replies", "unknown_reported_result")
      end
    end

    def reported_result_spans(checks)
      indexed = Array(@raw["checks"]).filter_map do |row|
        next unless row.is_a?(Hash) && row["status"] == "done"

        span = @spans[row["result_span"]]
        span if span&.source == "technician"
      end
      located = checks.filter_map do |row|
        next unless row["status"] == "done" && row["result"].present?

        found = TurnPerception.locate(row["result"], @turn)
        next unless found["status"] == "located"

        TurnSpans::Span.new("technician", found["fragment"], found["start"], found["end"])
      end
      indexed + located
    end

    def reported_datum?(reply, done)
      evidence = Array(reply["indexed_spans"]).select { |span| span.is_a?(TurnSpans::Span) && span.source == "technician" }
      return false if evidence.empty?

      evidence.all? { |span| done.any? { |result| TurnSpans.same_numbered_fragment?(span, result, @turn) } }
    end

    def reject(field, reason)
      @errors << { "field" => field, "reason" => reason }
      nil
    end

    def drop(field, reason)
      @field_drops << { "field" => field, "reason" => reason }
      nil
    end
  end
end
