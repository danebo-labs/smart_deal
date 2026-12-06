# frozen_string_literal: true

module Rag
  # Versioned question and answer contract stored on the existing episode.
  # The version is chosen once, when the episode is opened, and then stays
  # fixed. Publishing a question does not select it. On the new contract,
  # Ruby assigns local ids when a question is published. A reply points at
  # the history message and, when it names a slice, at character offsets Ruby
  # has checked. The reply does not replace the turn with a label or a
  # paraphrase. Episodes without qc stay on the previous reading.
  module AnswerContract
    VERSION = 1
    STATES = %w[complete partial unknown contradictory].freeze
    CONTEXTUAL_STATES = [ *STATES, "obsolete", "deferred" ].freeze
    ROLES = %w[main clarification declared].freeze
    DECLARED_LIMIT = 2
    SETTLED = %w[complete unknown obsolete deferred].freeze
    CLEARED_STATUS = "cleared_in_test"
    ID_LIMIT = 10_000
    MAX_REPLY_SPANS = 4
    DESIGNATOR = /(?<![[:alnum:]-])(?:[A-Z]{2,}|[A-Za-z]+-?\d[A-Za-z\d-]*)(?![[:alnum:]-])/

    module_function

    # Ids and parts belong to an episode already selected as the new contract.
    # This does not write qc. A legacy episode stays legacy.
    def stamp!(episode)
      return unless active?(episode)

      question = episode.pending_question
      return unless question.is_a?(Hash) && question["type"] == "documented_context"
      return if question["question"].blank?

      question["id"] = question["id"].presence || allocate_id!(episode, "q", "q")
      return if question["id"].blank?

      parts = Array(question["parts"]).select { |part| part.is_a?(Hash) }
      unless parts.any? { |part| part["role"] == "main" && part["id"].present? && part["text"].present? }
        part_id = allocate_id!(episode, "p", "p")
        return if part_id.blank?

        parts << { "id" => part_id, "role" => "main", "text" => question["question"].to_s }
      end
      shown = question["shown"]
      if shown.is_a?(Hash) && shown["question"].present? &&
          parts.none? { |part| part["role"] == "clarification" && part["id"].present? && part["text"].present? }
        part_id = allocate_id!(episode, "p", "p")
        if part_id.present?
          parts << { "id" => part_id, "role" => "clarification", "text" => shown["question"].to_s }
        end
      end
      question["parts"] = parts
      episode.pending_question = question
    end

    def keep_open_formulation?(question, plan)
      ref = plan.is_a?(Hash) ? plan["question_ref"].to_s : ""
      ref.match?(/\Aq\d+\z/) && question.is_a?(Hash) && question["id"].to_s == ref
    end

    def payload_questions(episode)
      question = episode.pending_question
      return nil unless question.is_a?(Hash) && question["id"].present?

      parts = open_parts(episode).map { |part|
        { "id" => part["id"], "role" => part["role"], "text" => part["text"] }
      }
      return nil if parts.empty?

      [ { "id" => question["id"], "parts" => parts } ]
    end

    def open_checks(episode)
      question = episode.pending_question
      open_parts(episode).map do |part|
        { "part_id" => part["id"], "text" => part["text"], "purpose" => PendingQuestion.purpose_for_followup(question["purpose"]), "why" => question["why"] }
      end
    end

    def indexed_evidence_failure(part, state, evidence)
      if evidence.any? { |span| span.source == "photo" } && !state.in?(%w[complete partial])
        return "invalid_photo_state"
      end

      "subject_mismatch" if subject_mismatch?(part["text"], evidence.map(&:text))
    end

    def subject_mismatch?(question, evidence)
      subjects = question.to_s.scan(DESIGNATOR).map(&:upcase)
      named = evidence.flat_map { |text| text.scan(DESIGNATOR) }.map(&:upcase)
      subjects.any? && named.any? && (subjects & named).empty?
    end

    def open_parts(episode)
      question = episode.pending_question
      return [] unless question.is_a?(Hash)

      Array(question["parts"]).select { |part| open_part?(episode, question, part) }
    end

    # The selected open check carries its own question and targets. With one
    # open check, that check is the pending question. The same reading applies
    # to any manual.
    def open_review_question(episode, part_id)
      return unless episode

      pending = episode.pending_question
      return unless pending.is_a?(Hash)

      parts = open_parts(episode)
      return pending if parts.empty?

      part = parts.find { |row| row["id"] == part_id } if part_id
      part ||= parts.first if part_id.nil? && parts.one?
      return unless part

      part["role"] == "clarification" ? pending["shown"] : pending
    end

    def open_part?(episode, question, part)
      return false unless part.is_a?(Hash)
      state = part_state(episode, part["id"])
      safety_unknown = state == "unknown" && question["purpose"] == "safety"
      return false if settled?(state) && !safety_unknown

      text = part["text"].to_s
      return false if text.blank?

      text == question["question"].to_s || text == question.dig("shown", "question").to_s
    end

    def open_reply_proposed?(episode, turn, proposals, photo_context: nil)
      return false unless active?(episode)

      parts = open_parts(episode).pluck("id")
      question_id = episode.pending_question&.dig("id")
      admitted = admitted_text(turn)
      proposals.any? do |reply|
        part_id = reply["part_id"]
        state = reply["state"]
        question_id.present? && reply["question_id"] == question_id &&
          parts.include?(part_id) && STATES.include?(state) &&
          reply_span(admitted, reply, photo_context).is_a?(Hash) &&
          !reply_block(episode, part_id, state, supersedes_ids(reply))
      end
    end

    def part_state(episode, part_id)
      state_of(current_replies(episode, part_id))
    end

    # The documented-context question is answered and settled in every part
    # that is not a declared one. A publication that asks nothing leaves
    # nothing waiting on it. A question nobody answered is not settled.
    def settled_pending?(episode)
      return false unless active?(episode)

      question = episode.pending_question
      return false unless question.is_a?(Hash) && question["type"] == "documented_context"

      parts = Array(question["parts"]).select { |part| part.is_a?(Hash) && part["role"] != "declared" }
      parts.any? && parts.all? { |part| settled?(part_state(episode, part["id"])) }
    end

    # The documented-context question is complete in every part that is not a
    # declared one. A publication that asks nothing leaves nothing waiting on
    # it. unknown and partial are not complete: an unknown keeps the
    # technician's correction on the question, and a partial is still owed.
    def completed_pending?(episode)
      return false unless active?(episode)

      question = episode.pending_question
      return false unless question.is_a?(Hash) && question["type"] == "documented_context"

      parts = Array(question["parts"]).select { |part| part.is_a?(Hash) && part["role"] != "declared" }
      parts.any? && parts.all? { |part| part_state(episode, part["id"]) == "complete" }
    end

    def settled?(state)
      SETTLED.include?(state)
    end

    def required_checks(episode)
      return [] unless active?(episode)

      question = episode.pending_question
      active = Array(question&.dig("parts")).filter_map do |part|
        next if part["role"] == "declared"

        state = part_state(episode, part["id"])
        next if state.in?(%w[complete obsolete deferred]) || (state == "unknown" && question["purpose"] != "safety")

        { "question_id" => question["id"], "part_id" => part["id"], "purpose" => PendingQuestion.purpose_for_followup(question["purpose"]), "text" => part["text"], "asked_cid" => question["asked_cid"] }.compact
      end
      historical = episode.replies.pluck("p").uniq.filter_map do |part_id|
        current = current_replies(episode, part_id)
        row = current.last
        next unless row && row["purpose"] && Array(question&.dig("parts")).none? { |part| part["id"] == part_id }

        state = state_of(current)
        next unless state.in?(%w[partial contradictory]) || (state == "unknown" && row["purpose"] == "safety")

        { "question_id" => row["q"], "part_id" => part_id, "purpose" => PendingQuestion.purpose_for_followup(row["purpose"]), "reply_cid" => row["cid"], "asked_cid" => row["asked_cid"] }.compact
      end
      active + historical
    end

    def deferred?(episode, part_id)
      episode.replies.any? { |reply| reply["p"] == part_id && reply["state"] == "deferred" }
    end

    # Called only when applying the selected next step. A deferral is a
    # ledger transition, never a technician reply.
    def defer!(episode, deferral, correlation_id)
      qid, pid = deferral.values_at("question_id", "part_id")
      return "already_deferred" if deferred?(episode, pid)

      seq = episode.id_seq.merge("r" => episode.id_seq["r"] + 1)
      return "id_limit" if seq["r"] >= ID_LIMIT

      previous = current_replies(episode, pid).pluck("id")
      reply = deferral.except("question_id", "part_id").merge(
        "id" => "r#{seq['r']}", "q" => qid, "p" => pid, "state" => "deferred",
        "cid" => correlation_id, "purpose" => "diagnostic"
      )
      reply["of"] = previous if previous.any?
      episode.id_seq = seq
      episode.replies += [ reply ]
      nil
    end

    # Reserve room for the new pending and its deferral using only retired
    # history. A superseded reply can go while its deferral and evidence stay.
    def make_room_for_pending!(episode, payload, previous_question, correlation_id)
      protected_parts = Array(previous_question&.dig("parts")).pluck("id")
      superseded = []
      completed = []

      episode.replies.group_by { |row| row["p"] }.each do |part_id, rows|
        next if protected_parts.include?(part_id)
        next if rows.any? { |row| row["cid"] == correlation_id || row["purpose"] == "safety" }

        current = current_replies(episode, part_id)
        if current.one? && current.first["state"] == "deferred"
          superseded << (rows - current)
        elsif current.present? && current.all? { |row| row["state"] == "complete" }
          completed << rows
        end
      end

      kept = episode.replies
      (superseded + completed).reject(&:empty?).each do |rows|
        kept -= rows
        next if ActiveEpisode.budget_refused?(payload.merge("replies" => kept.presence).compact)

        episode.replies = kept
        return true
      end
      false
    end

    # except names reply ids to leave out. CheckOutcome uses it to read the
    # state a part had before this turn's replies, with the same rules.
    def current_replies(episode, part_id, except: [])
      rows = Array(episode.replies).select { |reply| reply["p"] == part_id.to_s && except.exclude?(reply["id"]) }
      covered = rows.flat_map { |reply| Array(reply["of"]) }
      rows.reject { |reply| covered.include?(reply["id"]) }
    end

    def part_state_without(episode, part_id, reply_ids)
      state_of(current_replies(episode, part_id, except: reply_ids))
    end

    def active?(episode)
      episode.respond_to?(:qc) && episode.qc == VERSION
    end

    # The only writer of qc. ActiveEpisode.open calls this on a new episode,
    # before that episode is interpreted. The product default is VERSION.
    # nil and any other value leave the legacy reading, for an episode opened
    # that way on purpose. Publishing a question does not call this. A stored
    # episode without qc stays on the legacy reading.
    def select!(episode, requested)
      episode.qc = requested == VERSION ? VERSION : nil
      episode
    end

    def label(episode)
      active?(episode) ? "contract" : "legacy"
    end

    # contract is the version selected when this episode was opened.
    # Publishing a question does not change it. field is absent, empty,
    # invalid, or present. None of those values invents an association.
    def apply!(episode, turn:, correlation_id:, proposals:, contract:, field:, photo_context: nil)
      report = {
        "route" => contract ? "contract" : "legacy",
        "field" => field.to_s,
        "stored" => [],
        "refused" => []
      }
      unless contract
        Array(proposals).each { |raw| report["refused"] << refusal(raw, "not_contract") }
        return report
      end

      admitted = admitted_text(turn)
      Array(proposals).each do |raw|
        reason = store_one!(episode, admitted, correlation_id, raw, photo_context)
        if reason
          report["refused"] << refusal(raw, reason)
        else
          report["stored"] << episode.replies.last["id"]
          reply = episode.replies.last
          note_missing(report, reply["id"], raw)
          next unless reply["purpose"] == "diagnostic"

          (report["next_questions"] ||= {})[reply["id"]] = raw["next_question"] if raw["next_question"].present?
          (report["intervention_blocked_by"] ||= []) << reply["id"] if raw["blocks_intervention"] == true
        end
      end
      report
    end

    # What the interpreter said the part still asks. Trace only: the stored
    # reply and the episode budget do not carry it.
    def note_missing(report, reply_id, raw)
      text = raw["missing"] if raw.is_a?(Hash)
      return unless text.is_a?(String) && text.present?

      (report["missing"] ||= {})[reply_id] = text
    end

    def reconstruct(reply, session)
      return nil unless reply.is_a?(Hash) && reply["state"] != "deferred"

      if reply["sp"]
        message = SessionContextBuilder.companion_message_for(session, reply["cid"]) if reply["sp"].any? { |source,| source == "technician" }
        technician = SessionContextBuilder.companion_message_text(message) if message
        photo = session.case_photo_context_for(reply["cid"])&.reply_text if
          reply["sp"].any? { |source,| source == "photo" } && session.respond_to?(:case_photo_context_for)
        return reconstruct_spans(reply["sp"], technician: technician, photo: photo)
      end

      if reply["src"] == "photo"
        return nil unless session.respond_to?(:case_photo_context_for)

        context = session.case_photo_context_for(reply["cid"])
        return reply_slice(reply, context&.reply_text)
      end

      message = SessionContextBuilder.companion_message_for(session, reply["cid"])
      return nil unless message.is_a?(Hash)

      reply_slice(reply, SessionContextBuilder.companion_message_text(message))
    end

    # The technician's words a reply covers, cut out of the text of the turn
    # that carried them. Nil when the stored offsets do not fit that text.
    def reply_slice(reply, body)
      return nil unless reply.is_a?(Hash) && body.is_a?(String)
      if reply["sp"]
        return reconstruct_spans(reply["sp"], technician: body, photo: (body if reply["src"] == "photo"))
      end
      return body unless reply.key?("a") || reply.key?("b")

      start = reply["a"]
      finish = reply["b"]
      return nil unless start.is_a?(Integer) && finish.is_a?(Integer)
      return nil unless start >= 0 && finish >= start && finish <= body.length

      body[start...finish]
    end

    def reconstruct_spans(spans, technician:, photo:)
      texts = spans.map do |source, start, finish|
        reply_slice({ "a" => start, "b" => finish }, source == "photo" ? photo : technician)
      end
      texts.join(" … ") if texts.none?(&:nil?)
    end

    def stored_spans(raw)
      return unless raw.is_a?(Array) && raw.size.between?(2, MAX_REPLY_SPANS)

      raw if raw.all? do |row|
        next false unless row.is_a?(Array) && row.size == 3

        source, start, finish = row
        source.in?(%w[technician photo]) && start.is_a?(Integer) && finish.is_a?(Integer) && start >= 0 && finish > start
      end
    end

    def context_lines(episode, session)
      return [] unless active?(episode)

      lines = Array(episode.replies).filter_map { |reply|
        next if reply["state"] == "deferred"

        text = reconstruct(reply, session)
        cut = cut_note(session, reply)
        if text.nil?
          "Respuesta #{reply['id']} a #{reply['q']}.#{reply['p']}: el texto no se reconstruyó desde el historial. El estado almacenado no se usa como respuesta reconstruida.#{cut}"
        else
          "Respuesta #{reply['id']} a #{reply['q']}.#{reply['p']} #{reply['state']}: «#{text}».#{cut}"
        end
      }
      lines + conflict_lines(episode)
    end

    # Settled parts stay out of the open question. The ids let a later turn
    # name the reply it replaces. A missing source does not carry the state
    # as if the text had been reconstructed.
    def correction_refs(episode, session = nil)
      return [] unless active?(episode)

      question = episode.pending_question
      return [] unless question.is_a?(Hash)

      qid = question["id"].to_s
      Array(question["parts"]).flat_map { |part|
        next [] unless part.is_a?(Hash)
        next [] if open_part?(episode, question, part)

        current_replies(episode, part["id"]).map { |reply|
          text = session ? reconstruct(reply, session) : nil
          row = { "id" => reply["id"], "question_id" => qid, "part_id" => part["id"] }
          if text.nil?
            row["text_available"] = false
          else
            row["text"] = text
            row["state"] = reply["state"]
          end
          row
        }
      }
    end

    def conflict_refs(episode)
      return [] unless active?(episode)

      question = episode.pending_question
      return [] unless question.is_a?(Hash)

      Array(question["parts"]).filter_map { |part|
        next unless part.is_a?(Hash)
        next unless part_state(episode, part["id"]) == "contradictory"

        ids = current_replies(episode, part["id"]).pluck("id")
        next if ids.size < 2

        { "question_id" => question["id"], "part_id" => part["id"], "reply_ids" => ids }
      }
    end

    def admitted_text(turn)
      text = turn.to_s
      cap = ConversationSession::USER_TEXT_MAX_CHARS
      text.length <= cap ? text : text[0, cap]
    end

    def allocate_id!(episode, key, prefix)
      seq = (episode.id_seq || { "q" => 0, "p" => 0, "r" => 0 }).dup
      number = seq[key].to_i + 1
      return nil if number >= ID_LIMIT

      seq[key] = number
      episode.id_seq = seq
      "#{prefix}#{number}"
    end

    def store_one!(episode, admitted, correlation_id, raw, photo_context)
      return "not_a_reply" unless raw.is_a?(Hash)
      if raw["source"] == "photo"
        return "invalid_photo_source" unless photo_context&.correlation_id == correlation_id &&
          raw["part_id"].present? && raw["state"].in?(%w[complete partial])
      end
      return retire_one!(episode, admitted, correlation_id, raw) if raw["state"] == "obsolete"

      question = episode.pending_question
      return "unknown_question" unless question.is_a?(Hash)

      qid = raw["question_id"].to_s
      state = raw["state"].to_s
      return "unknown_question" unless qid == question["id"].to_s && qid.match?(/\Aq\d+\z/)
      return store_declared!(episode, admitted, correlation_id, raw, question) if raw["part_id"].nil?

      pid = raw["part_id"].to_s
      return "invalid_state" unless STATES.include?(state)

      part = Array(question["parts"]).find { |item| item.is_a?(Hash) && item["id"] == pid }
      return "unknown_part" unless part

      evidence = raw["indexed_spans"]
      if evidence
        return "closed_part" unless open_part?(episode, question, part)
        return "invalid_photo_source" if evidence.any? { |item| item.source == "photo" } && photo_context&.correlation_id != correlation_id

        reason = indexed_evidence_failure(part, state, evidence)
        return reason if reason
      end

      span = reply_span(admitted, raw, photo_context)
      return span if span.is_a?(String)
      return "invalid_span" unless span.is_a?(Hash) && span[:ranged]

      referenced = supersedes_ids(raw)
      blocked = reply_block(episode, pid, state, referenced)
      return blocked if blocked
      if question["purpose"] && state == "complete"
        replaced = current_replies(episode, pid).select do |row|
          row["state"] == "partial" || (question["purpose"] == "safety" && row["state"] == "unknown")
        end
        referenced |= replaced.pluck("id")
      end

      seq = episode.id_seq.dup
      seq["r"] = seq["r"].to_i + 1
      reply = {
        "id" => "r#{seq['r']}",
        "q" => qid,
        "p" => pid,
        "state" => state,
        "cid" => correlation_id.to_s
      }
      reply["src"] = "photo" if raw["source"] == "photo"
      if span[:ranged]
        reply["a"] = span[:a]
        reply["b"] = span[:b]
      end
      reply["sp"] = span[:spans] if span[:spans]&.many?
      reply["of"] = referenced if referenced.any?
      reply["purpose"] = question["purpose"] if question["purpose"]
      reply["asked_cid"] = question["asked_cid"] if question["asked_cid"]
      targets = reply_targets(question, part, state)
      reply["t"] = targets if targets
      return "budget" unless fits?(episode, reply, seq)

      episode.id_seq = seq
      episode.replies = Array(episode.replies) + [ reply ]
      nil
    end

    def retire_one!(episode, admitted, correlation_id, raw)
      qid = raw["question_id"]
      pid = raw["part_id"]
      current = current_replies(episode, pid)
      check = required_checks(episode).find { |row| row.values_at("question_id", "part_id") == [ qid, pid ] }
      return "not_retirable" unless check&.dig("purpose") == "diagnostic" && [ nil, "partial" ].include?(state_of(current))

      reason = raw["reason"].squish if raw["reason"].is_a?(String)
      return "missing_retirement_reason" unless reason.present? && reason.length <= TurnPerception::MAX_MISSING_CHARS

      span = raw["indexed_spans"].present? ? indexed_reply_span(admitted, raw["indexed_spans"], nil) : span_for(admitted, raw)
      return span if span.is_a?(String)

      seq = episode.id_seq.merge("r" => episode.id_seq["r"] + 1)
      return "id_limit" if seq["r"] >= ID_LIMIT

      reply = { "id" => "r#{seq['r']}", "q" => qid, "p" => pid, "state" => "obsolete", "cid" => correlation_id.to_s,
                "a" => span[:a], "b" => span[:b], "purpose" => "diagnostic", "why" => reason }
      asked = check["asked_cid"] || episode.pending_question&.dig("asked_cid")
      reply["asked_cid"] = asked if asked
      reply["of"] = current.pluck("id") if current.any?
      return "budget" unless fits?(episode, reply, seq)

      episode.id_seq = seq
      episode.replies += [ reply ]
      nil
    end

    # A cleared test leaves diagnostic checks unverified. The fixed status is
    # not a technician fragment and not a manual citation.
    def release_cleared!(episode, correlation_id)
      required_checks(episode).each do |check|
        next unless check["purpose"] == "diagnostic"

        seq = (episode.id_seq || { "q" => 0, "p" => 0, "r" => 0 }).dup
        seq["r"] = seq["r"].to_i + 1
        return "id_limit" if seq["r"] >= ID_LIMIT

        reply = {
          "id" => "r#{seq['r']}", "q" => check["question_id"], "p" => check["part_id"],
          "state" => "deferred", "cid" => correlation_id.to_s, "purpose" => "diagnostic",
          "asked_cid" => (check["asked_cid"] || correlation_id).to_s,
          "src" => "status", "why" => CLEARED_STATUS
        }
        text = check["text"].to_s.squish.first(240)
        reply["text"] = text if text.present?
        return "budget" unless fits?(episode, reply, seq)

        episode.id_seq = seq
        episode.replies += [ reply ]
      end
      nil
    end

    # A clause the technician added, not an answer to a published part. The
    # part text is that slice. It carries no documentary target. Two is the
    # maximum kept on the current question. Offsets name a slice of one
    # message: a span overlaps another declared span only when both replies
    # carry the same correlation id. The byte budget is the episode budget.
    def store_declared!(episode, admitted, correlation_id, raw, question)
      return "invalid_state" unless raw["state"].to_s == "unknown"

      span = span_for(admitted, raw)
      return span if span.is_a?(String)
      return "invalid_span" unless span.is_a?(Hash) && span[:ranged]

      parts = Array(question["parts"]).select { |item| item.is_a?(Hash) }
      declared = parts.select { |part| part["role"] == "declared" }
      return "declared_limit" if declared.size >= DECLARED_LIMIT

      fragment = admitted[span[:a]...span[:b]]
      return "overlap" if declared.any? { |part|
        range = current_span(episode, part["id"])
        next false unless range && range[2] == correlation_id.to_s

        spans_overlap?(span[:a], span[:b], range[0], range[1])
      }

      referenced = supersedes_ids(raw)
      previous_seq = (episode.id_seq || { "q" => 0, "p" => 0, "r" => 0 }).dup
      previous_parts = parts.map(&:dup)
      part_id = allocate_id!(episode, "p", "p")
      return restore_declared(episode, question, previous_seq, previous_parts, "id_limit") if part_id.blank?

      question["parts"] = parts + [ { "id" => part_id, "role" => "declared", "text" => fragment } ]
      episode.pending_question = question
      blocked = reply_block(episode, part_id, "unknown", referenced)
      return restore_declared(episode, question, previous_seq, previous_parts, blocked) if blocked

      seq = episode.id_seq.dup
      seq["r"] = seq["r"].to_i + 1
      reply = {
        "id" => "r#{seq['r']}",
        "q" => question["id"].to_s,
        "p" => part_id,
        "state" => "unknown",
        "cid" => correlation_id.to_s,
        "a" => span[:a],
        "b" => span[:b]
      }
      reply["of"] = referenced if referenced.is_a?(Array) && referenced.any?
      unless fits?(episode, reply, seq)
        return restore_declared(episode, question, previous_seq, previous_parts, "budget")
      end

      episode.id_seq = seq
      episode.replies = Array(episode.replies) + [ reply ]
      nil
    end

    def current_span(episode, part_id)
      reply = current_replies(episode, part_id).reverse.find { |row|
        row["a"].is_a?(Integer) && row["b"].is_a?(Integer)
      }
      reply && [ reply["a"], reply["b"], reply["cid"].to_s ]
    end

    def spans_overlap?(left, left_end, right, right_end)
      left < right_end && right < left_end
    end

    def restore_declared(episode, question, seq, parts, reason)
      episode.id_seq = seq
      question["parts"] = parts
      episode.pending_question = question
      reason
    end

    # A quote is located in the admitted turn. One exact match becomes the
    # stored offsets. Several matches, a missing match, and a missing quote
    # are refusals. They do not invalidate the perception.
    def reply_span(admitted, raw, photo_context)
      return indexed_reply_span(admitted, raw["indexed_spans"], photo_context) if raw["indexed_spans"]
      return span_for(admitted, raw) unless raw["source"] == "photo"

      photo_context&.reply_span(raw["quote"]) || "quote_not_in_photo"
    end

    def indexed_reply_span(admitted, evidence, photo_context)
      return "invalid_span" unless evidence.is_a?(Array) && evidence.size.between?(1, MAX_REPLY_SPANS)

      photo = photo_context&.reply_text if evidence.any? { |span| span.source == "photo" }
      return "invalid_span" unless evidence.all? do |span|
        body = span.source == "photo" ? photo : admitted
        body && span.start >= 0 && span.finish > span.start && body[span.start...span.finish] == span.text
      end

      primary = evidence.find { |span| span.source == "technician" } || evidence.first
      spans = evidence.map { |span| [ span.source, span.start, span.finish ] }
      { ranged: true, a: primary.start, b: primary.finish, spans: spans }
    end

    def span_for(admitted, raw)
      return "invalid_span" unless raw.is_a?(Hash) && raw.key?("quote") && raw["quote"].is_a?(String)

      found = TurnPerception.locate(raw["quote"], admitted)
      case found["status"]
      when "located"
        { ranged: true, a: found["start"], b: found["end"] }
      when "quote_ambiguous"
        "quote_ambiguous"
      else
        "quote_not_literal"
      end
    end

    def supersedes_ids(raw)
      value = raw["supersedes"]
      return [] if value.nil?

      ids = value.is_a?(Array) ? value : [ value ]
      return :invalid unless ids.all? { |id| id.is_a?(String) && id.match?(/\Ar\d+\z/) }

      ids
    end

    def reply_block(episode, part_id, state, ids)
      return "invalid_supersedes" if ids == :invalid

      current = current_replies(episode, part_id)
      return "invalid_supersedes" if ids.any? && ids.any? { |id| current.none? { |reply| reply["id"] == id } }

      state_now = state_of(current)
      return "settled" if deferred?(episode, part_id)
      if state_now == "contradictory" && state != "contradictory"
        conflicting = current.select { |reply| reply["state"] == "contradictory" }.pluck("id")
        return "invalid_supersedes" if (conflicting - ids).any?
      end
      safety_unknown = state_now == "unknown" &&
        episode.pending_question&.dig("purpose") == "safety"
      return "settled" if settled?(state_now) && !safety_unknown && ids.empty? && state != "contradictory"

      nil
    end

    def refusal(raw, reason)
      row = { "reason" => reason }
      row["part_id"] = raw["part_id"].to_s if raw.is_a?(Hash) && raw["part_id"].present?
      row
    end

    def conflict_lines(episode)
      conflict_refs(episode).map { |conflict|
        ids = conflict["reply_ids"].join(", ")
        "#{conflict['question_id']}.#{conflict['part_id']} en conflicto: hay versiones vigentes (#{ids}). Ninguna queda elegida como hecho resuelto."
      }
    end

    def state_of(current)
      return nil if current.empty?
      return "deferred" if current.any? { |reply| reply["state"] == "deferred" }
      return "contradictory" if current.any? { |reply| reply["state"] == "contradictory" }

      current.last["state"]
    end

    # The documented item the unknown reply could not identify. It belongs to
    # the part's own question, so a later clarification does not replace it.
    def reply_targets(question, part, state)
      return nil unless state == "unknown"

      source = if part["text"].to_s == question["question"].to_s
        question["targets"]
      elsif question["shown"].is_a?(Hash) && part["text"].to_s == question.dig("shown", "question").to_s
        question.dig("shown", "targets")
      end
      targets = Array(source).filter_map { |item| PendingQuestion.documented_target(item) }.first(2)
      targets.presence
    end

    def fits?(episode, reply, seq)
      payload = episode.serial_hash
      payload["qc"] = VERSION
      payload["id_seq"] = seq
      payload["replies"] = Array(episode.replies) + [ reply ]
      payload.compact!
      return true if JSON.generate(payload).bytesize <= ActiveEpisode.max_bytes

      # An unindexed sentence does not crowd out a reply. The save drops
      # excerpts before it drops a check or an observation.
      payload.delete("excerpts")
      return true unless ActiveEpisode.budget_refused?(ActiveEpisode.compact_work_payload(payload))

      # A complete answer to an open part, or the technician declining it, may
      # displace older bounded context in the same order as serialization.
      # Refused, the part stays required and the same question comes back.
      # Other proposals keep the existing reservation rule so a partial or
      # unrelated reply cannot evict it.
      displace = (%w[complete unknown].include?(reply["state"]) && open_parts(episode).any? { |part| part["id"] == reply["p"] }) ||
        reply["state"] == "obsolete" || (reply["state"] == "deferred" && reply["src"] == "status")
      return false unless displace

      candidate = episode.fork
      candidate.id_seq = seq
      candidate.replies = payload["replies"]
      !ActiveEpisode.budget_refused?(candidate.to_h)
    end

    def cut_note(session, reply)
      return "" if reply["src"] == "photo"

      message = SessionContextBuilder.companion_message_for(session, reply["cid"])
      return "" unless message.is_a?(Hash) && SessionContextBuilder.companion_message_cut?(message)

      " Texto almacenado truncado en el historial, no es el mensaje íntegro."
    end
    private_class_method :note_missing, :store_one!, :retire_one!, :store_declared!, :current_span, :spans_overlap?,
      :restore_declared, :span_for, :reply_span, :supersedes_ids, :reply_block, :refusal,
      :state_of, :reply_targets, :fits?, :allocate_id!
  end
end
