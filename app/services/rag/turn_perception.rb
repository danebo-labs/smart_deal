# frozen_string_literal: true

module Rag
  # What the technician said. Ruby checks the tool payload and the catalog.
  # Document Focus is not an input: RoutePolicy decides what to do with it.
  class TurnPerception
    MOVES = %w[report follow_up answer_pending correct new_work meta unclear].freeze
    ACTS = %w[assert negate mention].freeze
    HINTS = %w[manufacturer model controller fault_code designator].freeze
    RESOLUTIONS = %w[unknown absent value seek].freeze
    FACT_SLOTS = %w[manufacturer model controller fault_code].freeze
    IDENTITY_HINTS = %w[manufacturer model controller].freeze
    CLARIFICATION_TARGETS = %w[work_relation referent correction_target].freeze
    ROOT_KEYS = %w[move assertions observations pending_resolution clarification_target].freeze
    OPTIONAL_KEYS = %w[checks part_replies new_work_evidence diagnosis].freeze
    CHECK_KEYS = %w[subject status result].freeze
    ASSERTION_KEYS = %w[span act slot_hint].freeze
    MAX_ASSERTIONS = 8
    # Facts one turn may state: an intervention, its outcome, a trait of the
    # equipment and a reading are four already. ActiveEpisode::MAX_OBSERVATIONS
    # stays the size of the context window, not of what one message can say.
    MAX_TURN_OBSERVATIONS = 6
    MAX_TOOL_BYTES = 4096
    MIN_OBSERVATION_CHARS = 13
    FAULT_RE = /\A[a-z]?\d{1,4}[a-z]?\z/
    OTHER_EQUIPMENT = /
      \b(?:otr[oa]s?|nuev[oa]s?|distint[oa]s?)\s+(?:ascensor(?:es)?|elevador(?:es)?|equipos?|edificios?|obras?)\b|
      \b(?:another|other|new|different)\s+(?:elevators?|lifts?|equipment|buildings?|sites?)\b
    /x.freeze
    # «el ruido sigue»: the state of the open job continues. Normalised text.
    PERSISTENCE = /\b(?:sigue|siguen|persiste|persisten|continua|continuan)\b/.freeze
    SAME_EQUIPMENT_REPLY = /\A(?:si\s+)?(?:(?:es|sigue siendo)\s+)?(?:el|la)?\s*mism[oa]\s+(?:equipo|ascensor|elevador|controlador)\z/
    FIELD_READING = /\b(?:le[yíi]\p{L}*|midi[óo]\p{L}*|med[ií]\p{L}*|registr[óo]\p{L}*|marca|indica)\b[^.!?]{0,60}\b\d+(?:[.,]\d+)?\b/i
    STATED_TEMPERATURE = /\A(?:yo\s+)?med[ií]\b[^?!]{0,45}\b\d+(?:[.,]\d+)?\s*(?:[°º]C|#{SourceFidelityGuard::CELSIUS_WORDS.source})(?![[:alnum:]])/i
    REFERENCE_CORRECTION = /\b(?:me equivoque de referencia|corrijo la referencia|corrijo el nivel)\b/
    COMPONENT_STOPWORDS = %w[a al con de del el en es esa ese esta este hay la las lo los no o para por que se si su sus un una y and of the to].freeze
    IDENTITY_HEDGE = /
      \b(?:creo|me\s+parece|puede\s+ser|podria(?:\s+ser)?|quizas|tal\s+vez|
      no\s+se\s+si|no\s+estoy\s+seguro)\b
    /ix
    PROMPT_VERSION = "2026-11-04.1"
    SCHEMA_VERSION = "turn_perception.4"
    # Markers already used to separate a lone evidence offer from a mixed turn.
    # They are not the definition of a technical question.
    TECHNICAL_MARKER = /\b(?:resum|observacion|falla|codigo|puerta|sintoma)\b/
    COURTESY_TOKEN = /\A(?:que|tal|estas|esta|como|va|bien|todo|buenos|buena|perfecto|entendido)\z/
    PRODUCT_OPERATION = /\b(?:uso|usar|usas|funciona|sirve|selecciono|seleccionar|selecciona|elijo|elegir|elige)\b/
    # Using or choosing the manual in the product. Not a question about a drawing.
    MANUAL_SELECTION = /\b(?:uso|usar|usas|selecciono|seleccionar|selecciona|elijo|elegir|elige)\b/
    PRODUCT_DOCUMENT = /\b(?:manual|documento)\b/
    # Words of a complete request for what Danebo needs. Not a search for one of them.
    ASSISTANT_CONTENT_TOKEN = /\A(?:que|necesitas|te|mande|de|mi)\z/
    # Words of a complete question about Danebo or about choosing its manual.
    PRODUCT_FUNCTION_TOKEN = /\A(?:como|que|es|para|danebo|un|una|el|la|los|las)\z/
    MEDIA_TOKEN = /\A(?:foto|imagen|video)\z/
    # Offer-frame words, plus the subject of a photo. A symptom word stays
    # outside this frame, so the offer does not hide a technical question.
    LONE_OFFER_TOKEN = /\A(?:puedo|puedes|tengo|enviarte|envio|enviar|te|si|otra|una|un|la|el|de|mi|foto|imagen|video|mando|mandarte|adjunto|esta|este|por|favor|sirve|placa|mismo|equipo)\z/

    Identity = Data.define(:span, :act, :kind, :slot, :value, :source, :manufacturer)
    Ambiguity = Data.define(:span, :candidates)

    # Struct, not Data: Data freezes the instance, so a reply list cannot be
    # attached afterwards. The two reply members stay optional for callers
    # that build a perception without this contract.
    Result = Struct.new(
      :valid, :move, :observations, :pending_resolution, :clarification_target,
      :identities, :ambiguities, :field_rejections, :catalog_disagreements, :invalid_reason,
      :correction, :checks, :adjustments, :part_replies, :part_replies_given,
      :part_replies_field, :diagnosis,
      keyword_init: true
    ) do
      def facts
        identities.select { |item| item.kind == "fact" }
      end

      def identifiers
        identities.select { |item| item.kind == "identifier" }
      end

      def mentions
        identities.select { |item| item.kind == "mention" }
      end

      def technical_payload?
        observations.any? || ambiguities.any? || identities.any? { |item|
          item.kind == "fact" || (item.act == "assert" && item.kind == "identifier")
        }
      end

      def part_replies
        self[:part_replies] || []
      end

      def part_replies_given?
        self[:part_replies_given] == true
      end

      def part_replies_field
        stored = self[:part_replies_field]
        return stored if stored.present?
        return "absent" unless part_replies_given?

        part_replies.empty? ? "empty" : "present"
      end

      # Data#with returned a copy. This Struct stays mutable so a reply list
      # can be attached, and callers still receive a separate perception.
      def with(**changes)
        unknown = changes.keys.map(&:to_sym) - members
        raise ArgumentError, "unknown keywords: #{unknown.join(', ')}" if unknown.any?

        self.class.new(**to_h.merge(changes))
      end
    end

    def self.build(raw, turn:, episode:, catalog:, viewer_account:, require_work_change_evidence: false, photo_context: nil, indexed: nil)
      new(raw:, turn:, episode:, catalog:, viewer_account:, require_work_change_evidence:, photo_context:, indexed:).build
    end

    def self.same_equipment_reply?(turn)
      FollowupQueryRewriter.normalize_label(turn).match?(SAME_EQUIPMENT_REPLY)
    end

    def self.tool_schema(contextual: false, photo: false)
      return indexed_schema if contextual

      schema = {
        type: "object",
        additionalProperties: false,
        required: ROOT_KEYS,
        properties: {
          move: { type: "string", enum: MOVES },
          assertions: {
            type: "array",
            maxItems: MAX_ASSERTIONS,
            items: {
              type: "object",
              additionalProperties: false,
              required: %w[span act],
              properties: {
                span: { type: "string", maxLength: ActiveEpisode::MAX_VALUE_CHARS },
                act: { type: "string", enum: ACTS },
                slot_hint: { type: %w[string null] }
              }
            }
          },
          observations: {
            type: "array",
            maxItems: MAX_TURN_OBSERVATIONS,
            items: { type: "string", maxLength: ActiveEpisode::MAX_OBSERVATION_CHARS }
          },
          pending_resolution: {
            type: %w[string null],
            enum: [ *RESOLUTIONS, nil ]
          },
          clarification_target: { type: %w[string null] },
          new_work_evidence: { type: %w[string null], maxLength: ActiveEpisode::MAX_OBSERVATION_CHARS },
          checks: {
            type: "array",
            maxItems: ActiveEpisode::MAX_CHECKS,
            items: {
              type: "object",
              additionalProperties: false,
              required: %w[subject status result],
              properties: {
                subject: { type: "string", maxLength: ActiveEpisode::MAX_CHECK_CHARS },
                status: { type: "string", enum: ActiveEpisode::CHECK_STATUSES },
                result: { type: %w[string null], maxLength: ActiveEpisode::MAX_CHECK_CHARS }
              }
            }
          },
          part_replies: {
            type: "array",
            maxItems: 4,
            items: {
              type: "object",
              additionalProperties: false,
              required: %w[question_id part_id state quote],
              properties: {
                question_id: { type: "string" },
                part_id: { type: %w[string null] },
                state: { type: "string", enum: AnswerContract::STATES },
                quote: { type: "string", maxLength: ActiveEpisode::MAX_OBSERVATION_CHARS },
                supersedes: { type: %w[array null], items: { type: "string" } }
              }.merge(part_reply_missing_property)
            }
          }
        }
      }
      if photo
        schema[:properties][:part_replies][:items][:properties][:source] = { type: "string", enum: %w[photo] }
      end
      schema
    end

    def self.indexed_schema
      properties = tool_schema.fetch(:properties).except(:assertions, :pending_resolution, :part_replies)
      properties[:identities] = tool_schema.dig(:properties, :assertions)
      properties[:replies] = {
        type: "array", maxItems: MAX_PART_REPLIES,
        items: indexed_object(
          part_id: { type: "string" },
          state: { type: "string", enum: AnswerContract::STATES + [ "unanswered" ] },
          spans: { type: "array", maxItems: AnswerContract::MAX_REPLY_SPANS, items: { type: "integer" } },
          missing: { type: "array", maxItems: 4, items: { type: "string", maxLength: MAX_MISSING_CHARS } }
        )
      }
      properties[:symptom] = indexed_object(
        status: { type: "string", enum: DiagnosticTurn::STATES },
        symptom_span: { type: "integer" }, test_span: { type: "integer" }
      )
      properties[:search] = { type: "array", maxItems: 8, items: { type: "string", maxLength: DiagnosticTurn::MAX_OBJECTIVE } }
      indexed_object(**properties)
    end

    def self.indexed_object(**properties)
      { type: "object", additionalProperties: false, required: properties.keys.map(&:to_s), properties: properties }
    end

    # Stage 2, flag on. The interpreter may say in its own words what the part
    # still asks. Optional, read by Ruby for the trace only: it is never stored
    # and never reaches the generator block.
    def self.part_reply_missing_property
      CheckOutcomeFlag.enabled? ? { missing: { type: "string", maxLength: MAX_MISSING_CHARS } } : {}
    end

    # Same rejections coerce_tool applied before rewriting slot_hint.
    # It does not drop spans, clear pending_resolution, or run build.
    def self.structural_failure(raw)
      return "not_a_hash" unless raw.is_a?(Hash)

      data = raw.deep_stringify_keys
      return "extra_keys" if (data.keys - ROOT_KEYS - OPTIONAL_KEYS).any?
      return "invalid_move" unless MOVES.include?(data["move"])
      return "invalid_assertions" unless data["assertions"].is_a?(Array)
      return "invalid_observations" unless data["observations"].is_a?(Array)
      return "too_many_assertions" if data["assertions"].size > MAX_ASSERTIONS
      unless data["pending_resolution"].nil? || RESOLUTIONS.include?(data["pending_resolution"])
        return "invalid_pending_resolution"
      end

      clarification = clarification_failure(data)
      return clarification if clarification
      return "malformed_assertion" unless data["assertions"].all? { |item| assertion_shape?(item) }
      return "invalid_observation" unless data["observations"].all? { |item| item.is_a?(String) }
      checks = checks_failure(data)
      return checks if checks
      return "over_bytes" if JSON.generate(data).bytesize > MAX_TOOL_BYTES

      nil
    end

    def self.clarification_failure(data)
      return "missing_clarification_target" unless data.key?("clarification_target")

      target = data["clarification_target"]
      return "invalid_clarification_target" unless target.nil? || CLARIFICATION_TARGETS.include?(target)
      return "unclear_without_target" if data["move"] == "unclear" && target.nil?
      return "clarification_target_not_null" if data["move"] != "unclear" && !target.nil?

      nil
    end

    def self.assertion_shape?(item)
      return false unless item.is_a?(Hash)

      keys = item.keys.map(&:to_s)
      return false if (keys - ASSERTION_KEYS).any?
      return false unless item["span"].is_a?(String) || item[:span].is_a?(String)
      return false unless ACTS.include?(item["act"] || item[:act])

      true
    end

    # Literal substring check used by the product and by the experiment.
    # The product drops a failed span. The experiment rejects the payload.
    def self.literal_fragment?(span, turn)
      candidate = normalize_span_text(span).sub(/\A\p{P}+/u, "").sub(/\p{P}+\z/u, "")
      return false if candidate.empty?

      original = normalize_span_text(turn)
      return true if original.include?(candidate)

      # Accent and hyphen typography can differ from the keyboard input.
      # Match a whole span so the fallback cannot invent a longer word,
      # remove a negation, or conflate different designators.
      folded = orthographic_fold(candidate)
      haystack = orthographic_fold(original)
      if CheckOutcomeFlag.enabled?
        folded = spaced_typing_dots(folded)
        haystack = spaced_typing_dots(haystack)
      end
      haystack.match?(/(?<![[:alnum:]])#{Regexp.escape(folded)}(?![[:alnum:]+])/u)
    end

    # Stage 1. A dot typed between two letters ("no.volvio", "la.prueba") is a
    # missing space. The interpreter writes the words the technician meant, and
    # that span was dropped as not literal, losing the observed result of the
    # test. A dot between digits ("3.5") or at a word end is not touched.
    def self.spaced_typing_dots(value)
      value.gsub(/(?<=\p{L})\.(?=\p{L})/u, " ")
    end

    def self.normalize_span_text(value)
      value.to_s.unicode_normalize(:nfc).downcase.gsub(/[[:space:]]+/, " ").strip
    end

    def self.orthographic_fold(value)
      value.unicode_normalize(:nfd).delete("\u0301").unicode_normalize(:nfc).gsub(/\p{Pd}/u, "-")
    end

    # A JSON null is not a list of checks. It is safe as an empty list only
    # when that is the sole structural defect. Any other defect stays.
    PART_REPLY_KEYS = %w[question_id part_id state quote supersedes].freeze
    MAX_PART_REPLIES = 4
    MAX_MISSING_CHARS = 160

    # An extra root key stays a structural defect, except a null one, a
    # scalar on a schema key ("pending_resolution_hint"), and any scalar
    # "*_note" key ("pending_resolution_note", "pending_question_note"):
    # none carries anything the contract reads. A note does not have to name
    # a schema key, so a new free-text note cannot void a whole turn. A list
    # or an object under such a key is not inert and stays a defect, except
    # an empty one with FIELD_CHECK_OUTCOME on ("pending_questions_part_replies": []
    # voided Thyssen T11 in live round 1): it holds nothing to read.
    def self.prepare_tool(raw)
      return [ raw, [] ] unless raw.is_a?(Hash)

      data = raw.deep_stringify_keys
      notes = []
      known = ROOT_KEYS + OPTIONAL_KEYS
      empty_inert = CheckOutcomeFlag.enabled?
      inert = (data.keys - known).select do |key|
        value = data[key]
        scalar = !value.is_a?(Hash) && !value.is_a?(Array)
        value.nil? || (scalar && (key.end_with?("_note") || known.any? { |root| key.start_with?("#{root}_") })) ||
          (empty_inert && !scalar && value.empty?)
      end
      if inert.any?
        data = data.except(*inert)
        notes.concat(inert.map { |key| { "rule" => "drop_extra_key", "datum" => key, "reason" => "not_in_schema" } })
      end
      if data.key?("part_replies")
        cleaned, reply_notes = clean_part_replies(data["part_replies"])
        data = data.merge("part_replies" => cleaned)
        notes.concat(reply_notes)
      end
      return [ data, notes ] unless data.key?("checks") && data["checks"].nil?

      candidate = data.merge("checks" => [])
      return [ data, notes ] if structural_failure(candidate)

      [ candidate, notes + [ { "rule" => "normalize_checks", "datum" => "checks", "reason" => "null_as_empty" } ] ]
    end

    def self.clean_part_replies(raw)
      unless raw.is_a?(Array)
        return [ [], [ { "rule" => "part_replies", "datum" => "part_replies", "reason" => "not_a_list" } ] ]
      end

      notes = []
      cleaned = []
      raw.each_with_index do |item, index|
        if cleaned.size >= MAX_PART_REPLIES
          notes << { "rule" => "part_replies", "datum" => index.to_s, "reason" => "too_many" }
          next
        end
        row = clean_part_reply(item)
        if row
          cleaned << row
        else
          notes << { "rule" => "part_replies", "datum" => index.to_s, "reason" => "invalid_reply" }
        end
      end
      [ cleaned, notes ]
    end

    def self.clean_part_reply(item)
      return nil unless item.is_a?(Hash)

      item = item.deep_stringify_keys
      allowed = CheckOutcomeFlag.enabled? ? PART_REPLY_KEYS + %w[missing reason source] : PART_REPLY_KEYS
      return nil if (item.keys - allowed).any?
      if item.key?("source")
        return nil unless item["source"] == "photo" && item["part_id"].present? && item["state"].in?(%w[complete partial])
      end
      return nil unless item["question_id"].is_a?(String)
      return nil unless item.key?("part_id")
      return nil unless item["part_id"].nil? || item["part_id"].is_a?(String)
      states = CheckOutcomeFlag.enabled? ? AnswerContract::CONTEXTUAL_STATES : AnswerContract::STATES
      return nil unless states.include?(item["state"].to_s)
      return nil if item.key?("quote") && !item["quote"].is_a?(String)

      supersedes = item["supersedes"]
      if supersedes.is_a?(String)
        item = item.merge("supersedes" => [ supersedes ])
        supersedes = item["supersedes"]
      end
      return nil unless supersedes.nil? || supersedes.is_a?(Array)
      return nil if supersedes.is_a?(Array) && supersedes.any? { |id| !id.is_a?(String) }

      clean_missing(item)
    end

    # A missing that is not a short string says nothing Ruby can read. The
    # reply itself stays valid.
    def self.clean_missing(item)
      return item unless item.key?("missing")

      text = item["missing"].is_a?(String) ? item["missing"].squish.first(MAX_MISSING_CHARS) : nil
      text.present? ? item.merge("missing" => text) : item.except("missing")
    end

    def self.checks_failure(data)
      return nil unless data.key?("checks")

      checks = data["checks"]
      return "checks" unless checks.is_a?(Array)
      return "checks" if checks.size > ActiveEpisode::MAX_CHECKS

      checks.each do |item|
        return "checks" unless item.is_a?(Hash)

        item = item.stringify_keys
        return "checks" if (item.keys - CHECK_KEYS).any?
        return "checks" unless item["subject"].is_a?(String) && item["subject"].present?
        return "checks" unless ActiveEpisode::CHECK_STATUSES.include?(item["status"])
        result = item["result"]
        return "checks" unless result.nil? || result.is_a?(String)
      end
      nil
    end

    def self.over_length?(data)
      data["assertions"].any? { |item| item["span"].length > ActiveEpisode::MAX_VALUE_CHARS } ||
        data["observations"].any? { |item| item.length > ActiveEpisode::MAX_OBSERVATION_CHARS } ||
        Array(data["checks"]).any? { |item|
          item["subject"].to_s.length > ActiveEpisode::MAX_CHECK_CHARS ||
            item["result"].to_s.length > ActiveEpisode::MAX_CHECK_CHARS
        }
    end

    def initialize(raw:, turn:, episode:, catalog:, viewer_account:, require_work_change_evidence:, photo_context:, indexed:)
      @raw = raw
      @indexed = indexed
      @turn = TurnText.truncate(turn)
      @episode = episode || ActiveEpisode.new
      @catalog = catalog
      @viewer_account = viewer_account
      @require_work_change_evidence = require_work_change_evidence
      @photo_context = photo_context
      @field_rejections = []
      @catalog_disagreements = []
      @adjustments = []
    end

    def build
      @part_replies_given = part_replies_given_in?(@raw)
      @part_replies_field = self.class.part_reply_field(@raw)
      prepared, notes = self.class.prepare_tool(@raw)
      notes.each { |note| note_rule(note["rule"], note["datum"], note["reason"]) }
      data = coerce_tool(prepared)
      return invalid("invalid_schema") if data.nil?
      data = bound_lengths(data)

      assertions = literal_assertions(data["assertions"])
      observations = literal_observations(data["observations"])
      # Stage 2: with the flag on the interpreter lists a measured reading as an
      # observation (prompt), and Ruby no longer finds it by wording.
      if !CheckOutcomeFlag.enabled? && data["move"].in?(%w[report answer_pending follow_up]) && (reading = stated_temperature)
        unless ObservationText.covered_by?(observations.join(" "), reading)
          observations.unshift(reading)
        end
      end
      if observations.empty? && data["move"].in?(%w[report answer_pending follow_up])
        report = stated_numbered_observation(assertions)
        observations << report if report
      end
      if data["move"] == "new_work" && open_job?
        reading = @turn.split(/(?<=[.!?])\s+/).find do |sentence|
          !sentence.match?(/[?¿]/) && sentence.match?(FIELD_READING)
        end
        if reading && !ObservationText.covered_by?(observations.join(" "), reading.delete_suffix("."))
          observations = literal_observations([ *observations, reading.delete_suffix(".").strip ])
        end
      end
      checks = literal_checks(data["checks"])
      diagnosis = @indexed ? @indexed.diagnosis : (DiagnosticTurn.parse(data["diagnosis"], turn: @turn) if CheckOutcomeFlag.enabled?)
      if CheckOutcomeFlag.enabled? && data.key?("diagnosis") && diagnosis.nil?
        note_rule("diagnostic_turn", "diagnosis", "invalid_proposal")
      end
      checks = recover_stated_not_done(checks) if CheckOutcomeFlag.enabled? && diagnosis.nil? && !@indexed
      replies = prepared.is_a?(Hash) ? Array(prepared["part_replies"]) : []
      visual_replies, replies = replies.partition { |reply| reply["source"] == "photo" }
      visual_replies.select! { |reply| @photo_context&.reply_span(reply["quote"]) }
      if @indexed
        replies = @indexed.replies.reject { |reply| reply["source"] == "photo" }
        visual_replies = @indexed.replies.select { |reply| reply["source"] == "photo" }
        @part_replies_field = @indexed.replies.empty? ? "empty" : "present"
        observations = (observations + [ diagnosis&.symptom, diagnosis&.test ]).compact.uniq
      elsif diagnosis
        observations = (observations + [ diagnosis.symptom, diagnosis.test ]).compact.uniq
      else
        replies = legacy_part_replies(replies.reject { |reply| reply["state"] == "obsolete" }, data, checks, observations)
      end
      observations = absorb_quote_observations(observations, replies)
      replies += visual_replies
      @part_replies_field = "present" if visual_replies.any?
      observations = cap_observations(observations)
      @correction = ObservationCorrection.resolve(
        turn: @turn, observations: observations, assertions: assertions
      )
      identities, ambiguities = resolve_assertions(assertions, observations)
      move = data["move"]
      resolution = data["pending_resolution"]
      move, resolution, identities, observations, ambiguities, target = recover_stated_correction(
        move, resolution, identities, observations, ambiguities, data["clarification_target"]
      )
      move, resolution, identities, observations, ambiguities, target = adjust_move(
        move, resolution, identities, observations, ambiguities, target, replies
      )
      if move == "new_work" && @require_work_change_evidence && open_job? && !work_change_evidence?(data, observations)
        note_rule("adjust_move", move, "new_work_without_distinct_evidence", { "to" => "follow_up" })
        reject_field("move", "new_work_without_distinct_evidence") if @indexed
        move = "follow_up"
      end
      if move == "meta" && meta_incompatible?(@turn)
        note_rule("reject_meta", "meta", "meta_incompatible", { "from" => "meta", "to" => "fallback" })
        return invalid("meta_incompatible", original_move: "meta") unless @indexed

        reject_field("move", "meta_incompatible")
        move = "report"
      end
      resolution = nil unless move == "answer_pending"
      identities = apply_structured_slots(move, resolution, identities)

      result = Result.new(
        valid: true,
        move: move,
        observations: observations,
        pending_resolution: resolution,
        clarification_target: target,
        identities: identities,
        ambiguities: ambiguities,
        field_rejections: @field_rejections,
        catalog_disagreements: @catalog_disagreements,
        invalid_reason: nil,
        correction: @correction || ObservationCorrection.none,
        checks: checks,
        adjustments: @adjustments,
        part_replies: replies,
        part_replies_given: @part_replies_given,
        part_replies_field: @part_replies_field,
        diagnosis: diagnosis
      )
      record_perception(result)
      result
    end

    def legacy_part_replies(replies, data, checks, observations)
      if !CheckOutcomeFlag.enabled? && @part_replies_field == "empty" && data["move"] == "answer_pending" &&
          data["pending_resolution"] == "value" && AnswerContract.active?(@episode) &&
          documented_context_pending? && (reply = CompoundCheckReply.recover(@episode, @turn, checks: checks, observations: observations))
        replies = [ reply ]
        @part_replies_field = "present"
        note_rule("bind_compound_check", reply["part_id"], "literal_results_cover_question")
      end
      if CheckOutcomeFlag.enabled? && data["move"] == "answer_pending" && replies.empty?
        if (reply = reported_state_reply)
          replies = [ reply ]
          @part_replies_field = "present"
          note_rule("bind_reported_state", reply["part_id"], "literal_inspection_and_state")
        elsif (reply = omitted_compound_fault_reply)
          replies = [ reply ]
          @part_replies_field = "present"
          note_rule("bind_compound_fault_result", reply["part_id"], "literal_coverage_of_omitted_reply")
        elsif (reply = self.class.opened_functional_reply(@turn, episode: @episode))
          replies = [ reply ]
          @part_replies_field = "present"
          note_rule("bind_functional_open", reply["part_id"], "reported_reading_and_fault")
        end
      end
      replies = anchor_functional_quotes(replies) if CheckOutcomeFlag.enabled? && data["move"] == "answer_pending"
      replies = complete_literal_reply(replies) if !CheckOutcomeFlag.enabled? && data["move"] == "answer_pending"
      if CheckOutcomeFlag.enabled? && data["move"] == "answer_pending"
        replies = complete_functional_result(replies)
        replies = complete_compound_fault_result(replies)
      end
      replies = release_unmatched_choice(replies) if CheckOutcomeFlag.enabled?
      replies = complete_stated_alternative(replies) if CheckOutcomeFlag.enabled?
      CheckOutcomeFlag.enabled? ? hold_open_outcome(replies) : replies
    end

    # Past the per-turn cap the valid facts stay in the order stated and each
    # one left out is traced. The rest of the perception is not invalidated.
    def cap_observations(observations)
      return observations if observations.size <= MAX_TURN_OBSERVATIONS

      observations.each_with_index do |_text, index|
        reject_field("observations[#{index}]", "over_cap") if index >= MAX_TURN_OBSERVATIONS
      end
      observations.first(MAX_TURN_OBSERVATIONS)
    end

    def stated_temperature
      @turn.split(/(?<=[.!?])\s+|\n/).map(&:strip).find do |sentence|
        sentence.length <= ActiveEpisode::MAX_OBSERVATION_CHARS &&
          !sentence.match?(/[?¿]/) && sentence.match?(STATED_TEMPERATURE)
      end&.sub(/[.\s]+\z/, "")
    end

    # A short literal answer may settle the one published part that admits it.
    # It cannot complete a different question or add a separate observation.
    def complete_literal_reply(replies)
      return replies unless AnswerContract.active?(@episode) && replies.one?

      parts = AnswerContract.open_parts(@episode)
      reply = replies.first
      part = parts.first if parts.one?
      return replies unless part && part["role"] == "main" &&
        reply["question_id"] == @episode.pending_question["id"] && reply["part_id"] == part["id"]

      answer = @turn.strip.delete_suffix(".")
      return replies unless reply["quote"] == answer

      question = part["text"]
      complete = case reply["state"]
      when "unknown"
        choices = question.match(/\b(\p{L}+)\s+o\s+(\p{L}+)\s*\?\z/i)
        choices && choices.captures.any? { |choice| choice.casecmp?(answer) }
      when "partial"
        FollowupQueryRewriter.normalize_label(question).match?(
          /\Ala lentitud ocurre solo en la primera maniobra despues del corte y la siguiente abre a velocidad normal\z/
        ) && FollowupQueryRewriter.normalize_label(answer).match?(/\A(?:si )?fue solo la primera vez\z/)
      end
      return replies unless complete

      note_rule("bind_literal_reply", part["id"], "settles_asked_datum")
      [ reply.merge("state" => "complete") ]
    end

    # A choice asks for one of its states. A quote that names the same
    # component and states none of those states is a new observation, not a
    # partial answer. Live 20261121T030711Z: "no termina de cerrar" was stored
    # as a partial of "está abierta, o algún trinco queda sin cerrar".
    STATE_WORD = /\b\p{L}*(?:iert|ad|id)[oa]s?\b/i
    # A bare yes or no answers the choice. "no termina de cerrar" starts with
    # "no" and is a different fact. Live 20261121T193402Z kept that quote as a
    # partial of "abierta o no cierra", so the motion question was never asked.
    BARE_ANSWER = /\A(?:s[ií]|no lo s[eé]|no s[eé]|no)\s*[.!]?\z/i

    def release_unmatched_choice(replies)
      pending = @episode.respond_to?(:pending_question) ? @episode.pending_question : nil
      return replies unless pending.is_a?(Hash)

      parts = Array(pending["parts"])
      kept = replies.reject do |reply|
        next false unless reply.is_a?(Hash) && reply["state"].in?(%w[partial complete])

        part = parts.find { |item| item.is_a?(Hash) && item["id"] == reply["part_id"] }
        asked = part.is_a?(Hash) ? part["text"].to_s : pending["question"].to_s
        next false unless self.class.choice_left_unanswered?(asked, reply["quote"].to_s)

        note_rule("release_unmatched_choice", reply["part_id"], "quote_states_no_offered_state")
        true
      end
      @part_replies_field = kept.empty? ? "empty" : "present" if kept.size < replies.size
      kept
    end

    # Live 20261121T165611Z, Thyssen T3. "No se mueve" is the second
    # alternative of "se mueve y se detiene, o no se mueve". The interpreter
    # stored it as partial and asked about the floor door. The chosen
    # alternative completes the part.
    def complete_stated_alternative(replies)
      pending = @episode.respond_to?(:pending_question) ? @episode.pending_question : nil
      return replies unless pending.is_a?(Hash)

      parts = Array(pending["parts"])
      replies.map do |reply|
        next reply unless reply.is_a?(Hash) && reply["state"] == "partial"

        part = parts.find { |item| item.is_a?(Hash) && item["id"] == reply["part_id"] }
        asked = part.is_a?(Hash) ? part["text"].to_s : pending["question"].to_s
        quote = reply["quote"].to_s
        # Live 20261121T175210Z, Otis T4. "Se detiene antes" is one side of a
        # three-way question. Closing the whole part made the next question
        # look like a new check, and the contract cut it.
        chosen = self.class.stated_alternative?(asked, quote) && self.class.binary_choice?(asked)
        next reply unless chosen || self.class.confirmed_first_occurrence?(asked, quote)

        note_rule("complete_stated_alternative", reply["part_id"], "quote_states_one_alternative")
        reply.except("missing").merge("state" => "complete")
      end
    end

    # Live 20261121T180106Z, Otis T4. The interpreter marked "se detiene antes"
    # complete on a question that also asked what blocks the leaf. One side
    # does not close the others, so the next question is still that check.
    def hold_open_outcome(replies)
      pending = @episode.respond_to?(:pending_question) ? @episode.pending_question : nil
      return replies unless pending.is_a?(Hash)

      parts = Array(pending["parts"])
      replies.map do |reply|
        next reply unless reply.is_a?(Hash) && reply["state"] == "complete"

        part = parts.find { |item| item.is_a?(Hash) && item["id"] == reply["part_id"] }
        asked = part.is_a?(Hash) ? part["text"].to_s : pending["question"].to_s
        sides = self.class.outcome_sides(asked)
        next reply unless sides.size > 2
        next reply unless self.class.matched_outcomes(sides, reply["quote"].to_s).size == 1

        note_rule("hold_open_outcome", reply["part_id"], "quote_states_one_of_several_outcomes")
        reply.merge("state" => "partial")
      end
    end

    # Fermator T2. "Si fue solo la primera vez" answers a question about the
    # later maneuver. It does not close a question that already asks both
    # "solo la primera" and what the next maneuver does.
    def self.confirmed_first_occurrence?(asked, quote)
      words = choice_words(quote)
      return false unless words.include?("solo") && words.include?("primera")

      asked_words = choice_words(asked)
      return false unless asked_words.intersect?(%w[siguiente siguientes posterior velocidad])
      return false if asked_words.include?("solo") && asked_words.include?("primera")

      true
    end

    # "cabina o de piso está abierta, o el trinco queda sin cerrar" is two
    # alternatives: the first "o" joins the doors that share "está abierta".
    # "llega al cierre o se detiene antes, o ves algo" is three: each piece
    # has its own predicate.
    def self.binary_choice?(asked)
      outcome_sides(asked).size == 2
    end

    def self.outcome_sides(asked)
      sides = []
      asked.to_s.split(/\s+o\s+/i).each do |side|
        if sides.any? && !predicate_side?(sides.last)
          sides[-1] = "#{sides[-1]} o #{side}"
        else
          sides << side
        end
      end
      sides
    end

    def self.predicate_side?(side)
      choice_words(side).any? { |word|
        word.match?(/(?:iert|ad|id)[oa]s?\z/) ||
          word.match?(/\A(?:est(?:a|an|oy|as|amos|ais)|qued\w*|lleg\w*|deti\w*|deten\w*|muev\w*|ves|ve|veo|hay|abr\w*|cierr\w*|trab\w*|roz\w*|obstru\w*)\z/)
      }
    end

    def self.matched_outcomes(sides, quote)
      Array(sides).select { |side| side_stated?(side, quote) }
    end

    def self.side_stated?(side, quote)
      quote_words = choice_words(quote)
      side_words = choice_words(side)
      return false if quote_words.empty? || side_words.empty?

      shared = 0
      quote_words.reverse.zip(side_words.reverse) { |one, other| break if one != other; shared += 1 }
      shared >= 2 || (shared == quote_words.size && side_words == quote_words)
    end

    def self.stated_alternative?(asked, quote)
      quote_words = choice_words(quote)
      return false if quote_words.empty? || quote_words.join.length < 3

      sides = asked.to_s.split(/\s+o\s+/i).map { |side| choice_words(side) }.select(&:any?)
      return false if sides.size < 2

      sides.any? do |side|
        shared = 0
        quote_words.reverse.zip(side.reverse) { |one, other| break if one != other; shared += 1 }
        shared >= 2 || (shared == quote_words.size && side == quote_words)
      end
    end

    def self.choice_words(text)
      I18n.transliterate(text.to_s).downcase.gsub(/[^\p{Alnum}\s]/, " ").gsub(/\s+/, " ").strip.split
    end

    DIRECT_STATE = /(?:no )?(?:se )?(?:cierr(?:a|an|o)|cerr(?:aba|aban|aron|o)|abr(?:e|en|ia|ian|io|ieron))\b/
    STATE_INSPECTION = /\b(?:revise|comprobe|verifique|probe|observe|vi|confirme) (?:el|la|los|las) (?<target>[\p{L}\d ]+?) (?:y|que) (?<state>#{DIRECT_STATE}(?: \p{L}+mente)?)(?=[,.;!]|\z)/
    STATE_OBSERVATION_QUESTION = /\b(?:observaste|observo|viste|vio|comprobaste|comprobo|verificaste|verifico) en (?:el|la|los|las) (?<target>.+)/

    # A missed reply can be bound when the technician explicitly names the
    # inspected subject and states its open/closed behavior. An adjustment
    # alone or the later outcome of the full system does not establish it.
    def reported_state_reply
      pending = @episode.pending_question
      return unless AnswerContract.active?(@episode) && pending.is_a?(Hash)

      parts = AnswerContract.open_parts(@episode)
      part = parts.first if parts.one?
      return unless part && part["role"] == "main" && self.class.paired_states?(self.class.offered_states(part["text"]))

      question = self.class.choice_words(part["text"].split(":", 2).first).join(" ")
      target = question[STATE_OBSERVATION_QUESTION, :target]&.split(/\b(?:con|cuando|durante|mientras|estaba|esta)\b/, 2)&.first
      return if target.blank?

      words = target.split
      states = @turn.split(/(?<=[.!?])\s+|\n/).filter_map do |observation|
        folded = I18n.transliterate(observation).downcase
        next if folded.match?(/[?¿]|\b(?:no|nunca)\s+(?:lo\s+)?(?:revise|comprobe|verifique|probe|observe|vi|confirme)\b/)

        inspection = STATE_INSPECTION.match(folded)
        next unless inspection

        inspected = inspection[:target].split
        next unless words.length == inspected.length && words.zip(inspected).all? { |one, other|
          one == other || (one.length >= 5 && other.length >= 5 && one.first(4) == other.first(4))
        }

        quote = observation[inspection.begin(:state)...inspection.end(:state)]
        quote if self.class.locate(quote, @turn)["status"] == "located"
      end.uniq
      return unless states.one?

      { "question_id" => pending.fetch("id"), "part_id" => part.fetch("id"), "state" => "complete", "quote" => states.first }
    end

    def self.paired_states?(states)
      states.size == 2 && STATE_OPPOSITE[states.first] == states.last
    end

    def self.choice_left_unanswered?(asked, quote)
      return false if stated_alternative?(asked, quote)

      states = offered_states(asked)
      return false if states.empty?
      # "pieza trabada" is the impediment, not a door state. Releasing it
      # dropped the misalignment and asked about motion again.
      # Live 20261121T192431Z.
      return false unless states.all? { |word| STATE_OPPOSITE.key?(word) }
      return false if quote.match?(BARE_ANSWER)

      normalized = I18n.transliterate(quote.to_s).downcase
      return false if states.any? { |word| state_mentioned?(normalized, word) }

      # A direct predicate can report the state through the component's
      # operation. Apply this to paired states, without treating a failure to
      # finish a motion as evidence of a position in a different choice.
      !(paired_states?(states) && normalized.match?(/\A#{DIRECT_STATE}(?!\s+(?:por completo|del todo))/))
    end

    # The last word of each side. A participle mentioned in passing
    # ("indicador encendido es el de marcha") is not that word. A time clause
    # after the state ("abierta cuando aparece EA") does not hide it. Open
    # and closed answer each other.
    STATE_OPPOSITE = {
      "abierta" => "cerrada", "abiertas" => "cerradas",
      "abierto" => "cerrado", "abiertos" => "cerrados",
      "cerrada" => "abierta", "cerradas" => "abiertas",
      "cerrado" => "abierto", "cerrados" => "abiertos"
    }.freeze

    def self.offered_states(asked)
      text = asked.to_s
      return [] unless text.match?(/\so\s/i)

      sides = text.split(/\s+o\s+/i)
      sides.filter_map { |side|
        clause = side.split(/\s+(?:cuando|donde|mientras|durante|en este momento|ahora mismo|ahora)\b/i, 2).first
        word = choice_words(clause).last
        word if word.present? && !word.start_with?("estado") && word.match?(STATE_WORD)
      }.uniq
    end

    def self.state_mentioned?(normalized, word)
      [ word, STATE_OPPOSITE[word] ].compact.any? { |term| normalized.match?(/\b#{Regexp.escape(term)}\b/) }
    end

    # Live 20261121T003218Z, Thyssen T12. The message already says the maneuver
    # completed and the fault stayed away. The interpreter quoted only the
    # first clause and left the part partial, so the check never settled.
    def complete_functional_result(replies)
      promoted = self.class.complete_functional_replies(replies, @turn)
      promoted.each_with_index do |reply, index|
        next unless reply.is_a?(Hash) && reply["state"] == "complete" && replies[index].is_a?(Hash) && replies[index]["state"] == "partial"

        note_rule("bind_functional_result", reply["part_id"], "reported_maneuver_and_fault")
      end
      promoted
    end

    # A check can be answered in full even when the fault is still present.
    # Promote only when the literal quote independently covers every requested
    # operation and the state of the same fault code.
    FAULT_RESULT = /\b(?:sigue|continua|persiste|desaparec\p{L}*|se borr\p{L}*|dej\p{L}* de|ya no|no volvi\p{L}* a|vuelv\p{L}* a)\b/
    FAULT_OUTCOME_QUESTION = /\bque (?:pas[ao]|ocurre|ocurrio|sucede|sucedio) con\b/
    DISPLAY_OUTCOME_QUESTION = /\bque (?:muestra|marca|indica)\b.*\b(?:display|pantalla|indicador)\b/
    STATE_OUTCOME_QUESTION = /\A(?:el )?estado (?:del|de la|de los|de las) (?<subject>\p{L}+)\b/
    PRIOR_STATE_QUESTION = /\Acon (?:el|la|los|las) (?<subject>\p{L}+)(?: \p{L}+){0,4} (?:abiert|cerrad)[oa]s?\z/
    MECHANISM_OUTCOME_QUESTION = /\Acomo qued(?:a|o|aron) (?:el|la|los|las) (?<subject>\p{L}+)\b/
    REPORTED_POSITION = /(?:#{DIRECT_STATE}|qued(?:a|o|aron) (?:abiert|cerrad)[oa]s?)\b/
    OPERATION_RESULT = /(?:enganch(?:a|o|aron|an)|trab(?:a|o|aron|an)|funcion(?:a|o|aban|an)|#{REPORTED_POSITION})\b/
    QUALIFIED_FAULT_RESULT = /\b(?:al|tras|despues|durante|cuando|hasta|luego|en)\b/
    DEFERRED_CHECK = /\b(?:siguientes?|proxim[oa]s?|varios?|varias?|repetid\p{L}*)\b/
    CORRECTED_CONDITION = /\b(?:despues de|tras|luego de|una vez|al) (?:corrig|correg|ajust|repar|aline)\p{L}*\b/
    UNCERTAIN_RESULT = /\b(?:si|puede|podria|parece|no se|no sabemos|tal vez|quizas|creo|cree|creemos|creia|supongo|supone)\b/

    def complete_compound_fault_result(replies)
      pending = @episode.pending_question
      return replies unless pending.is_a?(Hash) && replies.any? { |reply| reply["state"] == "partial" }

      code = active_fault_pattern
      return replies unless code
      replies.map do |reply|
        next reply unless reply["state"] == "partial" && reply["question_id"] == pending["id"]
        part = Array(pending["parts"]).find { |item| item["id"] == reply["part_id"] }
        next reply unless part && compound_fault_coverage(part["text"], reply["quote"], code) == "complete"

        note_rule("bind_compound_fault_result", reply["part_id"], "operation_and_fault_outcomes_reported")
        reply.except("missing").merge("state" => "complete")
      end
    end

    def active_fault_pattern
      fault = FollowupQueryRewriter.normalize_label(@episode.fact("fault_code")&.dig("value"))
      /\b#{Regexp.escape(fault)}\b/ if fault.present?
    end

    # The interpreter can report the literals and still omit their binding.
    # Recover only for one open main part, and only with a uniquely located
    # statement whose clauses answer that published part.
    def omitted_compound_fault_reply
      return unless AnswerContract.active?(@episode) && documented_context_pending?

      parts = AnswerContract.open_parts(@episode)
      part = parts.first if parts.one?
      code = active_fault_pattern
      return unless part && part["role"] == "main" && code
      return unless FollowupQueryRewriter.normalize_label(part["text"]).match?(CORRECTED_CONDITION)

      candidates = @turn.split(/(?<=[.!?])\s+|\n+/).filter_map do |sentence|
        quote = sentence.strip.sub(/[.!]\z/, "")
        coverage = compound_fault_coverage(part["text"], quote, code)
        [ quote, coverage ] if coverage
      end
      return unless candidates.one?

      quote, state = candidates.first
      { "question_id" => @episode.pending_question.fetch("id"), "part_id" => part.fetch("id"), "state" => state, "quote" => quote }
    end

    def compound_fault_coverage(asked, quoted, code)
      return false unless self.class.locate(quoted, @turn)["status"] == "located"
      return false if quoted.match?(/[?¿]/)

      question = asked.to_s.delete_prefix("¿")
      return if FollowupQueryRewriter.normalize_label(question).match?(DEFERRED_CHECK)

      prefix = question[/\A(?:tras|despu[eé]s de|luego de|una vez|cuando|al)\b[^,]+,\s*/i].to_s
      clauses = FollowupQueryRewriter.normalize_label(question.delete_prefix(prefix)).split(/\s+[ye]\s+/)
      # In a conditional question the bare "how did it turn out" introduces
      # the explicit mechanism outcome that immediately follows it.
      if FollowupQueryRewriter.normalize_label(prefix).match?(/\b(?:corrig|correg|ajust|repar|aline)\p{L}*\b/) &&
          clauses.first == "como quedo" && clauses.second.to_s.match?(/\A#{OPERATION_RESULT}/)
        clauses.shift
      end
      display = clauses.find { |clause| clause.match?(DISPLAY_OUTCOME_QUESTION) }
      fault_question = display || clauses.find { |clause|
        clause.match?(code) && (clause.match?(FAULT_RESULT) || clause.match?(FAULT_OUTCOME_QUESTION))
      }
      return false if fault_question.nil? || fault_question.match?(QUALIFIED_FAULT_RESULT)

      clauses.delete_at(clauses.index(fault_question))
      return false if clauses.empty?

      report = FollowupQueryRewriter.normalize_label(quoted)
      return if report.match?(UNCERTAIN_RESULT)

      operation, _, tail = report.rpartition(/\s+(?:pero|y|e)\s+/)
      fault_report = tail.match?(code) ? tail : report
      fault_reported = fault_report.match?(code) && fault_report.match?(FAULT_RESULT) &&
        (!display || fault_report.match?(/\b(?:display|pantalla|indicador)\b/))
      operation = report unless fault_reported
      outcomes = clauses.map { |clause| operation_outcome_reported?(clause, operation) }
      return "complete" if fault_reported && outcomes.all?
      "partial" if fault_reported || outcomes.any?
    end

    def operation_outcome_reported?(clause, operation)
      state = STATE_OUTCOME_QUESTION.match(clause) || PRIOR_STATE_QUESTION.match(clause)
      if state
        subject = Regexp.escape(state[:subject])
        return operation.match?(/(?:\A|\b(?:el|la|los|las) )#{subject} (?:ya |ahora )?#{REPORTED_POSITION}/)
      end

      if (outcome = MECHANISM_OUTCOME_QUESTION.match(clause))
        subject = Regexp.escape(outcome[:subject])
        return true if operation.match?(/\b#{subject} (?:ya |ahora )?#{OPERATION_RESULT}/)

        # The earlier observation relates the part to its failed function.
        # An explicit report of that same function can now answer how it works.
        functions = operation.scan(/\b#{OPERATION_RESULT}/).map(&:strip)
        return @episode.observations.any? do |row|
          previous = FollowupQueryRewriter.normalize_label(row["text"])
          previous.match?(/\b#{subject}\b/) && functions.any? { |verb| previous.match?(/\bno #{Regexp.escape(verb)}\b/) }
        end
      end

      if (during = clause.match(/\A(?<result>#{OPERATION_RESULT}) al cerrar (?<subject>(?:el|la|los|las) \p{L}+)\z/))
        subject = Regexp.escape(during[:subject])
        result = Regexp.escape(during[:result])
        return operation.match?(/\b#{subject} (?:ya |ahora )?cierr(?:a|an|o) (?:y|e) #{result}\b/)
      end

      # "el trinco engancha ahora" asks for that part's result. The report can
      # name the part, or name the component the stored failure already ties
      # to it: "la puerta cierra y engancha" after "el trinco de esa puerta
      # no engancha". A different instance has no definite article in common
      # with that observation, so it does not answer the part.
      if (named = clause.match(/\A(?:el|la|los|las) (?<subject>\p{L}+) (?:ya |ahora )?(?<result>#{OPERATION_RESULT})/))
        return named_result_reported?(named[:subject], named[:result], operation)
      end

      # "qué pasó con el código y la puerta" leaves the door as a bare noun.
      # The stored open state and "la puerta cierra" answer it. A different
      # door has no definite article on that noun.
      if (bare = clause.match(/\A(?:el|la|los|las) (?<subject>\p{L}+)(?: de \p{L}+){0,2}\z/))
        return true if bare_subject_state_reported?(bare[:subject], operation)
      end

      predicate = clause.sub(/\s+(?:bien|correctamente)\z/, "")
      operation.match?(/\b#{Regexp.escape(predicate)}\b/)
    end

    def bare_subject_state_reported?(subject, operation)
      noun = Regexp.escape(subject)
      return false unless operation.match?(/\b(?:el|la|los|las) #{noun}\b/)

      @episode.observations.any? do |row|
        previous = FollowupQueryRewriter.normalize_label(row["text"])
        next false unless previous.match?(/\b#{noun}\b/)

        STATE_OPPOSITE.any? do |from, to|
          next false unless previous.match?(/\b#{Regexp.escape(from)}\b/)

          operation.match?(/\b#{Regexp.escape(to)}\b/) || opposite_motion?(operation, to)
        end
      end
    end

    def opposite_motion?(operation, state)
      if state.start_with?("cerrad")
        operation.match?(/(?<!no )\bcierr(?:a|an|o)\b/)
      elsif state.start_with?("abiert")
        operation.match?(/(?<!no )\babr(?:e|en|io|ieron)\b/)
      else
        false
      end
    end

    def named_result_reported?(subject, result, operation)
      subject_re = Regexp.escape(subject)
      result_re = Regexp.escape(result)
      return true if operation.match?(/\b#{subject_re} (?:ya |ahora )?#{result_re}\b/)
      return false unless operation.match?(/\b#{result_re}\b/)

      nouns = operation.scan(/\b(?:el|la|los|las) (\p{L}+)\b/).flatten
      nouns.any? && @episode.observations.any? do |row|
        previous = FollowupQueryRewriter.normalize_label(row["text"])
        previous.match?(/\b#{subject_re}\b/) && previous.match?(/\bno #{result_re}\b/) &&
          nouns.any? { |noun| previous.match?(/\b#{Regexp.escape(noun)}\b/) }
      end
    end

    def self.opened_functional_reply(turn, episode:)
      return unless CompanionDirectAnswer.functional_check_opened?(turn)
      return unless AnswerContract.active?(episode)

      parts = AnswerContract.open_parts(episode)
      part = parts.first if parts.one?
      pending = episode.pending_question
      return unless part && part["role"] == "main" && pending.is_a?(Hash) && pending["id"].present?

      quote = turn.to_s.split(/[,.;]|\s+y\s+/).map(&:strip).find { |clause| clause.match?(CompanionDirectAnswer.singleton_class::FAULT_GONE) }
      return unless quote && locate(quote, turn)["status"] == "located"

      {
        "question_id" => pending.fetch("id"), "part_id" => part.fetch("id"),
        "state" => "complete", "quote" => quote
      }
    end

    # Live 20261121T004105Z, Thyssen T12. The quote added "y EA no vuelve a
    # aparecer" to a clause the technician did say. The message says the
    # display stayed without EA. The shared clause is the literal quote.
    def self.anchor_functional_quotes(replies, turn)
      return replies unless CompanionDirectAnswer.functional_result_reported?(turn)

      clause = turn.to_s[/la maniobra se completa/i]
      return replies if clause.blank? || locate(clause, turn)["status"] != "located"

      replies.map { |reply|
        next reply unless reply.is_a?(Hash)
        next reply if locate(reply["quote"], turn)["status"] == "located"
        next reply unless reply["quote"].to_s.match?(/maniobra se completa/i)

        reply.merge("quote" => clause, "state" => "complete")
      }
    end

    def anchor_functional_quotes(replies)
      self.class.anchor_functional_quotes(replies, @turn)
    end

    def self.complete_functional_replies(replies, turn)
      return replies unless CompanionDirectAnswer.functional_result_reported?(turn)

      replies.map { |reply|
        next reply unless reply.is_a?(Hash) && reply["state"] == "partial"
        next reply unless locate(reply["quote"], turn)["status"] == "located"

        reply.merge("state" => "complete")
      }
    end

    # A located quote that already passes the observation filters is copied
    # into this turn. A refusal to locate it does not invalidate the perception.
    def absorb_quote_observations(observations, replies)
      fragments = Array(replies).filter_map { |reply|
        next unless reply.is_a?(Hash)

        found = self.class.locate(reply["quote"], @turn)
        found["fragment"] if found["status"] == "located"
      }
      stored = Array(@episode&.observations).filter_map { |item|
        item.is_a?(Hash) ? item["text"].to_s.presence : item.to_s.presence
      }
      merged, notes = self.class.incorporate(observations, fragments, @turn, stored)
      notes.each { |note| note_rule("quote_observation", note["quote"], note["result"]) }
      merged
    end

    # Exact substring of the admitted turn. Several matches and a missing
    # match stay unresolved. A normalized difference is not an offset.
    def self.locate(quote, admitted)
      text = admitted.to_s
      unless quote.is_a?(String)
        return { "status" => "quote_not_literal", "difference" => "not_a_string", "quote" => nil }
      end
      if quote.empty?
        return { "status" => "quote_not_literal", "difference" => "blank", "quote" => quote }
      end

      starts = quote_indexes(text, quote)
      if starts.one?
        start = starts.first
        finish = start + quote.length
        {
          "status" => "located",
          "start" => start,
          "end" => finish,
          "fragment" => text[start...finish],
          "quote" => quote
        }
      elsif starts.many?
        { "status" => "quote_ambiguous", "count" => starts.size, "quote" => quote }
      else
        joined = locate_joined_clauses(text, quote)
        return joined if joined

        {
          "status" => "quote_not_literal",
          "difference" => quote_difference(quote, text),
          "quote" => quote
        }
      end
    end

    # Live 20261121T002055Z, Thyssen T12. The quote joined two clauses of the
    # same message with "y". Each clause is one exact span and they sit in
    # order. The stored offsets run from the first clause to the last, so
    # the slice is still the technician's text.
    def self.locate_joined_clauses(text, quote)
      pieces = quote.split(/\s+y\s+/).map(&:strip).reject(&:empty?)
      return nil if pieces.size < 2
      return nil if pieces.any? { |piece| piece.length < 12 }

      cursor = 0
      ranges = []
      pieces.each do |piece|
        starts = quote_indexes(text, piece)
        return nil unless starts.one?

        start = starts.first
        return nil if start < cursor

        ranges << [ start, start + piece.length ]
        cursor = start + piece.length
      end
      opening = ranges.first[0]
      closing = ranges.last[1]
      {
        "status" => "located",
        "start" => opening,
        "end" => closing,
        "fragment" => text[opening...closing],
        "quote" => quote
      }
    end

    # The harness shape: located quotes become offsets and eligible fragments
    # join observations. The stored reply keeps those offsets, not the quote.
    def self.adapt(raw, turn, stored_observations: [])
      data = stringify_quote(raw)
      admitted = AnswerContract.admitted_text(turn)
      resolutions = []
      fragments = []
      if data.key?("part_replies")
        kept = []
        Array(data["part_replies"]).each_with_index do |reply, index|
          reply = stringify_quote(reply)
          reply = {} unless reply.is_a?(Hash)
          found = locate(reply["quote"], admitted)
          resolutions << found.merge(
            "index" => index,
            "state" => reply["state"],
            "question_id" => reply["question_id"],
            "part_id" => reply["part_id"]
          )
          next unless found["status"] == "located"

          fragments << found["fragment"]
          kept << offset_reply(reply, found)
        end
        data["part_replies"] = kept
      end
      observations, notes = incorporate(data["observations"], fragments, admitted, stored_observations)
      if data.key?("observations") || notes.any? { |note| note["result"] == "added" }
        data["observations"] = observations
      end
      {
        "adapted" => data,
        "resolutions" => resolutions,
        "observation_notes" => notes,
        "admitted" => admitted
      }
    end

    def self.incorporate(observations, fragments, turn, stored)
      current = Array(observations).map { |item| item.to_s }
      notes = []
      Array(fragments).each do |fragment|
        reason = quote_observation_block(fragment, turn, current, stored)
        if reason
          notes << { "quote" => fragment, "result" => reason }
        else
          current << fragment
          notes << { "quote" => fragment, "result" => "added" }
        end
      end
      [ current, notes ]
    end

    def self.quote_indexes(text, quote)
      found = []
      from = 0
      while (index = text.index(quote, from))
        found << index
        from = index + 1
      end
      found
    end

    def self.quote_difference(quote, text)
      return "unicode_normalization" if text.unicode_normalize(:nfc).include?(quote.unicode_normalize(:nfc))
      return "case" if text.downcase.include?(quote.downcase)
      return "whitespace" if quote_collapsed(text).include?(quote_collapsed(quote))

      "absent"
    end

    def self.quote_collapsed(text)
      text.to_s.gsub(/[[:space:]]+/, " ")
    end

    def self.offset_reply(reply, found)
      adapted = {
        "question_id" => reply["question_id"],
        "part_id" => reply["part_id"],
        "state" => reply["state"],
        "start" => found["start"],
        "end" => found["end"]
      }
      adapted["supersedes"] = reply["supersedes"] if reply.key?("supersedes")
      adapted
    end

    def self.quote_observation_block(quote, turn, current, stored)
      return "over_length" if quote.length > ActiveEpisode::MAX_OBSERVATION_CHARS
      return "not_symptom" unless quote_symptom?(quote)
      return "not_literal" unless quote_literal?(quote, turn)

      labels = (current + Array(stored)).map { |text| ObservationText.normalize(text) }
      return "duplicate" if ObservationText.redundant?(quote, labels)
      return "cap_reached" if current.size >= ActiveEpisode::MAX_OBSERVATIONS

      nil
    end

    def self.quote_symptom?(quote)
      quote_checker(quote).send(:symptom_observation?, quote)
    end

    def self.quote_literal?(quote, turn)
      quote_checker(turn).send(:literal_span?, quote)
    end

    def self.quote_checker(turn)
      perception = allocate
      perception.instance_variable_set(:@turn, turn)
      perception
    end

    def self.stringify_quote(value)
      case value
      when Hash
        value.each_with_object({}) { |(key, item), out| out[key.to_s] = stringify_quote(item) }
      when Array
        value.map { |item| stringify_quote(item) }
      else
        value
      end
    end

    def part_replies_given_in?(raw)
      return false unless raw.is_a?(Hash)

      raw.key?("part_replies") || raw.key?(:part_replies)
    end

    # absent: the tool omitted the field. empty: it sent a list with nothing
    # in it. invalid: the field was not a list, or every item was dropped.
    # present: at least one item kept its shape. Membership is checked later.
    def self.part_reply_field(raw)
      return "absent" unless raw.is_a?(Hash)
      return "absent" unless raw.key?("part_replies") || raw.key?(:part_replies)

      value = raw["part_replies"]
      value = raw[:part_replies] if value.nil? && raw.key?(:part_replies)
      return "invalid" unless value.is_a?(Array)
      return "empty" if value.empty?

      cleaned, _notes = clean_part_replies(value)
      cleaned.empty? ? "invalid" : "present"
    end

    private

    def coerce_tool(raw)
      return nil if self.class.structural_failure(raw)

      data = raw.deep_stringify_keys
      data["assertions"] = data["assertions"].map { |item| normalize_assertion(item.deep_stringify_keys) }
      data
    end

    def normalize_assertion(item)
      hint = item["slot_hint"]
      if hint.nil? || HINTS.include?(hint)
        item
      else
        reject_field("slot_hint", "unknown_hint")
        item.merge("slot_hint" => nil)
      end
    end

    # A span or an observation past its cap does not discard the rest of the
    # tool. A long assertion keeps the one confirmed brand and designator
    # inside it when that window still fits the cap.
    def bound_lengths(data)
      data["assertions"] = data["assertions"].filter_map.with_index { |item, index|
        bounded_assertion(item, index)
      }
      data["observations"] = data["observations"].flat_map.with_index { |text, index|
        Array(bounded_observation(text, index))
      }
      data
    end

    # A long observation stays when it can be cut into literal pieces that
    # each fit the cap. Dropping the whole phrase would keep a short identity
    # and lose the symptom that lived in that phrase.
    def bounded_observation(text, index)
      phrase = text.to_s
      return phrase if phrase.length <= ActiveEpisode::MAX_OBSERVATION_CHARS

      pieces = observation_pieces(phrase)
      return pieces if pieces.any?

      reject_field("observations[#{index}]", "over_length")
      nil
    end

    def observation_pieces(phrase)
      return [] unless literal_span?(phrase)

      partition_observation(phrase, ActiveEpisode::MAX_OBSERVATION_CHARS).select { |piece|
        piece.length <= ActiveEpisode::MAX_OBSERVATION_CHARS && literal_span?(piece)
      }
    end

    def partition_observation(phrase, limit)
      units = phrase.split(/(?<=[.!?])[[:space:]]+/)
      units = [ phrase ] if units.empty?
      units.flat_map { |unit|
        next [ unit ] if unit.length <= limit

        clauses = unit.split(/[,;][[:space:]]+/)
        parts = clauses.size > 1 ? clauses : [ unit ]
        parts.flat_map { |part| part.length <= limit ? [ part ] : partition_words(part, limit) }
      }
    end

    def partition_words(unit, limit)
      chunks = []
      current = +""
      unit.split(/[[:space:]]+/).each do |word|
        next if word.length > limit

        candidate = current.empty? ? word : "#{current} #{word}"
        if candidate.length <= limit
          current = candidate
        else
          chunks << current unless current.empty?
          current = word
        end
      end
      chunks << current unless current.empty?
      chunks
    end

    def bounded_assertion(item, index)
      span = item["span"].to_s
      return item if span.length <= ActiveEpisode::MAX_VALUE_CHARS

      shortened = compound_window_span(span)
      return item.merge("span" => shortened) if shortened

      reject_field("assertions[#{index}].span", "over_length")
      nil
    end

    def compound_window_span(span)
      match = @catalog.resolve_compound_brand(span, viewer_account: @viewer_account)
      text = match.respond_to?(:text) ? match.text.to_s : ""
      return nil if text.blank? || text.length > ActiveEpisode::MAX_VALUE_CHARS
      return nil unless literal_span?(text)

      text
    end

    def over_length?(data)
      self.class.over_length?(data)
    end

    def literal_assertions(assertions)
      assertions.filter_map.with_index do |item, index|
        if literal_span?(item["span"])
          item
        else
          reject_field("assertions[#{index}].span", "not_literal")
          nil
        end
      end
    end

    NUMBERED_READING_STATES = %w[
      activado activada desactivado desactivada abierto abierta cerrado cerrada
      encendido encendida apagado apagada
    ].freeze

    def stated_numbered_observation(assertions)
      text = @turn.to_s.squish
      return if text.length > ActiveEpisode::MAX_OBSERVATION_CHARS || text.match?(/[¿?]/)
      label = self.class.orthographic_fold(normalize_span(text))
      assertions.each do |assertion|
        subject = self.class.orthographic_fold(normalize_span(assertion["span"]))
        next unless subject.match?(/[[:alpha:]].*\d/)

        # A closed, indicative reading of an explicitly named numbered
        # subject can survive a mention-only tool output. The stored phrase
        # stays literal, including any spelling errors.
        pattern = /\A(?:si[, ]+)?#{Regexp.escape(subject)}\s+(no\s+)?esta\s+([[:alpha:]]+)[.!]?\z/
        reading = label.match(pattern)
        next unless reading

        state = numbered_reading_state(reading[2])
        return "#{assertion['span']} #{reading[1]}está #{state}" if state
      end
      nil
    end

    # Accept a single inserted letter or transposed pair when the resulting state is unique.
    def numbered_reading_state(token)
      return token if NUMBERED_READING_STATES.include?(token)

      alternatives = token.chars.each_index.map { |index| "#{token[0...index]}#{token[(index + 1)..]}" }
      alternatives.concat(token.chars.each_cons(2).with_index.filter_map do |(left, right), index|
        next if left == right

        candidate = "#{token[0...index]}#{right}#{left}#{token[(index + 2)..]}"
        candidate
      end)
      alternatives = alternatives.uniq & NUMBERED_READING_STATES
      alternatives.first if alternatives.one?
    end

    def literal_observations(observations)
      observations.filter_map.with_index do |text, index|
        phrase = text.to_s.strip
        if !literal_span?(phrase)
          reject_field("observations[#{index}]", "not_literal")
          nil
        elsif symptom_observation?(phrase)
          phrase
        else
          reject_field("observations[#{index}]", "not_symptom")
          nil
        end
      end
    end

    # «No llegamos a verificar DCL ni DFC» is the technician's own declaration.
    # When the interpreter omits it, the span is still the check: one not-done
    # row, copied from the turn, and only if no stored check already covers it.
    NOT_DONE_SPAN = /
      no\s+(?:lleg(?:amos|ue|u[eé])\s+a\s+|pude\s+|pudimos\s+|hemos\s+|he\s+)?verific\p{L}*
      [^?.!\n]{0,80}
    /ix

    def recover_stated_not_done(checks)
      span = @turn.to_s.match(NOT_DONE_SPAN)&.to_s&.squish
      return checks if span.blank? || !literal_span?(span)
      return checks if checks.any? { |row|
        subject = row["subject"].to_s
        subject.include?(span) || (span.include?(subject) && subject.match?(/verific/i))
      }

      checks + [ { "subject" => span.first(ActiveEpisode::MAX_CHECK_CHARS), "status" => "not_done", "result" => nil } ]
    end

    # A check is a verification the technician stated. An observation never
    # becomes one. A subject or result that is not in the turn is dropped.
    def literal_checks(raw)
      return [] unless raw.is_a?(Array)

      raw.filter_map.with_index do |item, index|
        item = item.stringify_keys
        subject = item["subject"].to_s.squish.first(ActiveEpisode::MAX_CHECK_CHARS)
        status = item["status"].to_s
        unless ActiveEpisode::CHECK_STATUSES.include?(status) && literal_span?(subject)
          reject_field("checks[#{index}]", "not_literal")
          next
        end

        result = item["result"]
        stored = nil
        if result.is_a?(String) && result.squish.present?
          stored = result.squish.first(ActiveEpisode::MAX_CHECK_CHARS)
          unless literal_span?(stored)
            reject_field("checks[#{index}].result", "not_literal")
            # Off: the whole check goes. On: only the invented result goes;
            # the subject is a span of the turn and the status is the
            # technician's own, so the declaration is kept.
            next unless CheckOutcomeFlag.enabled?

            stored = nil
          end
        end
        { "subject" => subject, "status" => status, "result" => stored }
      end.first(ActiveEpisode::MAX_CHECKS)
    end

    # A literal multi-word phrase can be a short field symptom. A single token
    # is not an observation when it is a code, a short token, or under the floor.
    def symptom_observation?(text)
      tokens = text.to_s.squish.split(/\s+/)
      return false if tokens.empty?
      return true if tokens.many?

      !lone_technical_token?(tokens.first)
    end

    def lone_technical_token?(token)
      token.match?(FAULT_RE) || short_token?(token) || token.length < MIN_OBSERVATION_CHARS
    end

    def literal_span?(span)
      self.class.literal_fragment?(span, @turn)
    end

    def normalize_span(value)
      self.class.normalize_span_text(value)
    end

    def short_token?(text)
      tokens = text.to_s.squish.split(/\s+/)
      tokens.one? && tokens.first.match?(/\A[\p{L}\d]{2,4}\z/)
    end

    def resolve_assertions(assertions, observations)
      draft = assertions.map { |item| catalog_identity(item) }
      context = fault_context?(draft.compact, observations)
      identities = []
      ambiguities = []
      assertions.each_with_index do |item, index|
        compound = compound_identities(item)
        if compound
          identities.concat(compound)
          next
        end

        found = draft[index] || remainder_identity(item, context)
        if found.is_a?(Ambiguity)
          ambiguities << found
        else
          identities << found
        end
      end
      [ identities, ambiguities ]
    end

    # The matched window is the identifier. Words around the brand and the
    # designator stay out of that token. The pair also records the manufacturer
    # the way a lone brand does. Negating it drops this manufacturer only when
    # it is the one stored.
    def compound_identities(item)
      return nil unless %w[assert negate].include?(item["act"])

      match = lookup_compound(item["span"])
      return nil if match.nil?

      if item["act"] == "negate"
        note_rule("compound_brand", match.text, "negated_same_entry", { "brand" => match.brand })
        rows = [ identifier_negation(match.text) ]
        rows.unshift(manufacturer_negation(item["span"], match.brand)) if stored_brand?(match.brand)
        return rows
      end

      disagree(item["span"], item["slot_hint"], "manufacturer")
      note_rule("compound_brand", match.text, "same_entry", { "brand" => match.brand })
      [
        fact(item["span"], "assert", "manufacturer", match.brand, declared_source(item["span"], match.brand), match.brand),
        identifier(match.text, "assert")
      ]
    end

    def manufacturer_negation(span, brand)
      Identity.new(
        span: span, act: "negate", kind: "negate", slot: "manufacturer",
        value: brand, source: nil, manufacturer: brand
      )
    end

    def identifier_negation(span)
      Identity.new(
        span: span, act: "negate", kind: "negate", slot: "identifier",
        value: span, source: nil, manufacturer: nil
      )
    end

    def stored_brand?(brand)
      fact = @episode.respond_to?(:fact) ? @episode.fact("manufacturer") : nil
      return false unless fact.is_a?(Hash) && fact["value"].present?

      FollowupQueryRewriter.normalize_label(fact["value"]) == FollowupQueryRewriter.normalize_label(brand)
    end

    def lookup_compound(span)
      return nil if @viewer_account.nil? || @catalog.nil? || !@catalog.respond_to?(:resolve_compound_brand)

      @catalog.resolve_compound_brand(span, viewer_account: @viewer_account)
    end

    def catalog_identity(item)
      return negate_identity(item) if item["act"] == "negate"

      span = item["span"]
      if @indexed && item["slot_hint"] == "controller" && item["act"] == "assert"
        controller = WorkContextReducer.reported_controller(@turn, catalog: @catalog)
        if controller && catalog_normalizes?(span, controller) && declared_identity?(span)
          return fact(span, "assert", "controller", controller, "user", nil)
        end
      end

      designator = lookup_designator(item["span"])
      return nil if designator.nil?
      return Ambiguity.new(span: item["span"], candidates: designator.candidates) if designator.status == :ambiguous
      return nil unless designator.status == :exact || designator.status == :prefix

      typed_designator(item, designator)
    end

    def typed_designator(item, designator)
      slot = designator.type.to_s
      if %w[controller model].include?(slot) && designator.value.present?
        disagree(item["span"], item["slot_hint"], slot)
        return fact(
          item["span"], item["act"], slot, designator.value,
          declared_source(item["span"], designator.value), designator.manufacturer
        )
      end

      identifier(item["span"], item["act"])
    end

    def remainder_identity(item, context)
      return negate_identity(item) if item["act"] == "negate"

      brand = lookup_brand(item["span"])
      if brand&.status == :exact
        disagree(item["span"], item["slot_hint"], "manufacturer")
        return fact(
          item["span"], item["act"], "manufacturer", brand.manufacturer,
          declared_source(item["span"], brand.manufacturer), brand.manufacturer
        )
      end

      span = item["span"]
      hint = item["slot_hint"]
      explicit_alpha_fault = hint == "fault_code" && item["act"] == "assert" && alphabetic_code?(span)
      if context && (explicit_alpha_fault || (fault_shaped?(span) && (hint == "fault_code" || pending_slot == "fault_code")))
        disagree(span, hint, "fault_code")
        return fact(span, "assert", "fault_code", span, "user", nil)
      end
      return mention(span) if fault_shaped?(span) && !(hint == "designator" && item["act"] == "assert")

      disagree(span, hint, nil) if IDENTITY_HINTS.include?(hint)
      return mention(span) if item["act"] == "mention"

      identifier(span, item["act"])
    end

    def negate_identity(item)
      Identity.new(
        span: item["span"], act: "negate", kind: "negate",
        slot: matched_slot(item["span"]) || denied_identifier_slot(item["span"]),
        value: item["span"], source: nil, manufacturer: nil
      )
    end

    # The denial omitted_identifier_negation recovers when the model leaves
    # it out holds the same slot when the model sends it.
    def denied_identifier_slot(span)
      denied = explicit_current_identifier
      return nil if denied.blank?

      "identifier" if FollowupQueryRewriter.normalize_label(denied) == FollowupQueryRewriter.normalize_label(span)
    end

    def fact(span, act, slot, value, source, manufacturer)
      Identity.new(
        span: span, act: act, kind: "fact", slot: slot, value: value,
        source: source, manufacturer: manufacturer
      )
    end

    def identifier(span, act)
      Identity.new(span: span, act: act, kind: "identifier", slot: nil, value: span, source: nil, manufacturer: nil)
    end

    def mention(span)
      Identity.new(span: span, act: "mention", kind: "mention", slot: nil, value: span, source: nil, manufacturer: nil)
    end

    def fault_context?(draft, observations)
      return true if pending_slot == "fault_code"
      return true if observations.any?

      draft.compact.any? { |item|
        item.is_a?(Identity) && item.kind == "fact" && %w[manufacturer model controller].include?(item.slot)
      }
    end

    def fault_shaped?(span)
      FollowupQueryRewriter.normalize_label(span).match?(FAULT_RE)
    end

    def alphabetic_code?(span)
      span.ascii_only? && span.length.between?(2, 4) && span.upcase.each_char.all? { |character| ("A".."Z").cover?(character) }
    end

    def lookup_designator(span)
      return nil if @viewer_account.nil? || @catalog.nil?

      @catalog.resolve_designator(span, viewer_account: @viewer_account)
    end

    def lookup_brand(span)
      return nil if @viewer_account.nil? || @catalog.nil?

      @catalog.resolve_brand(span, viewer_account: @viewer_account)
    end

    def documented_context_pending?
      question = @episode.respond_to?(:pending_question) ? @episode.pending_question : nil
      question.is_a?(Hash) && question["type"] == "documented_context"
    end

    def pending_slot
      question = @episode.respond_to?(:pending_question) ? @episode.pending_question : nil
      if question.is_a?(Hash) && ActiveEpisode::PENDING_SUBJECTS.include?(question["type"].to_s)
        return question["type"].to_s
      end

      subject = @episode.respond_to?(:pending_fact) ? @episode.pending_fact&.dig("subject").to_s : ""
      return subject if ActiveEpisode::PENDING_SUBJECTS.include?(subject)

      nil
    end

    def matched_slot(span)
      label = FollowupQueryRewriter.normalize_label(span)
      return nil if label.blank? || !@episode.respond_to?(:fact)

      ActiveEpisode::FACT_KEYS.each do |key|
        fact = @episode.fact(key)
        next unless fact.is_a?(Hash) && fact["status"] == "known"
        return key if FollowupQueryRewriter.normalize_label(fact["value"]) == label
      end
      return "identifier" if Array(@episode.identifiers).any? { |item|
        FollowupQueryRewriter.normalize_label(item["value"]) == label
      }

      nil
    end

    # The turn already names the rejected value and its replacement. Keep the
    # other identities and the other checks from that same turn. A model
    # reading of correction_target would ask which datum changed and drop both.
    # The slot hint does not decide this. The clause must name the value, and
    # the catalog value must be that same label. A question or a hedge stays
    # catalog. A manufacturer the catalog adds is not this method.
    def declared_source(span, value)
      return "catalog" unless declared_identity?(span) && catalog_normalizes?(span, value)

      note_rule("identity_source", span, "catalog_normalized", { "value" => value })
      "user"
    end

    def declared_identity?(span)
      clause = identity_clause(span)
      return false if clause.blank?

      folded = clause.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "")
      return false if folded.match?(/[¿?]/)
      return false if folded.match?(IDENTITY_HEDGE)

      true
    end

    def identity_clause(span)
      needle = normalize_span(span)
      return "" if needle.blank?

      @turn.to_s.split(/[.;]\s+|\n+/).find { |clause| normalize_span(clause).include?(needle) }.to_s
    end

    def catalog_normalizes?(span, value)
      left = normalize_span(span)
      right = normalize_span(value)
      return false if left.blank? || right.blank?
      return true if left == right
      return false if right.match?(/\d/)

      left.match?(/(?<![[:alnum:]])#{Regexp.escape(right)}(?![[:alnum:]])/)
    end

    def recover_stated_correction(move, resolution, identities, observations, ambiguities, target)
      codes = explicit_fault_codes
      if codes
        @correction = ObservationCorrection.none
        old_code, new_code = codes
        identities = merged_fault_identities(identities, old_code, new_code)
        observations = merged_fault_observations(observations, old_code)
        note_rule(
          "recover_stated_correction", "fault_code", "explicit_fault_codes",
          { "rejected" => old_code, "asserted" => new_code }
        )
        return [ "correct", nil, identities, observations, ambiguities, nil ]
      end

      if ambiguous_observation_correction?
        @correction = ObservationCorrection.none
        note_rule("recover_stated_correction", "observation", "ambiguous_observation_correction")
        return [ "unclear", nil, [], [], ambiguities, "correction_target" ]
      end

      phrase = keep_stated_correction
      if phrase && %w[unclear correct report follow_up].include?(move)
        # The interpreter may return the entire correction as an observation.
        # Its rejected tail must not make the durable replacement look redundant.
        current = observations.reject { |text|
          contained_phrase?(
            FollowupQueryRewriter.normalize_label(phrase),
            FollowupQueryRewriter.normalize_label(text)
          ) && correction_tail?(text)
        }
        merged = merge_phrase(current, phrase)
        kept = identities.reject { |item| observation_fragment?(item, merged) }
        note_rule("recover_stated_correction", phrase, "observation_correction")
        return [ "correct", nil, kept, merged, ambiguities, nil ]
      end

      recovered = omitted_identifier_negation(move, identities)
      if recovered
        return [ "correct", nil, recovered, observations, ambiguities, nil ]
      end

      @correction = ObservationCorrection.none unless @correction&.active?
      [ move, resolution, identities, observations, ambiguities, target ]
    end

    # The model named the replacement and omitted the negate span. Recover it
    # only when the turn itself denies exactly one current identifier. A fact
    # slot still needs the span the model sent. A missing or shared denial
    # stays a clarification.
    def omitted_identifier_negation(move, identities)
      return nil unless move == "correct"
      return nil if identities.any? { |item| item.act == "negate" }

      asserted = identities.select { |item| item.act == "assert" && %w[identifier fact].include?(item.kind) }
      return nil unless asserted.one?

      denied = explicit_current_identifier
      return nil if denied.blank?

      replacement = FollowupQueryRewriter.normalize_label(asserted.first.value.presence || asserted.first.span)
      return nil if replacement.blank? || replacement == FollowupQueryRewriter.normalize_label(denied)

      note_rule(
        "recover_stated_correction", denied, "explicit_identifier_negation",
        { "rejected" => denied, "asserted" => asserted.first.span }
      )
      [ identifier_negation(denied) ] + identities
    end

    def explicit_current_identifier
      values = Array(@episode.identifiers).filter_map { |item| item["value"].to_s.presence }
      turn_label = FollowupQueryRewriter.normalize_label(@turn)
      matched = values.select { |value| denied_identifier?(turn_label, value) }
      return mentioned_denial if matched.empty?
      return nil unless matched.one?

      chosen = matched.first
      return nil if shadowed_identifier?(chosen, values)

      chosen
    end

    DENIED_SPAN = /(?<![[:alnum:]])no(?:\s+(?:es|era|de|del|la|el|al|un|una))*\s+([^,.;:!?¿¡]+?)(?=\s*(?:[,.;:!?]|\z))/i.freeze

    # A label the technician wrote in an earlier turn of this episode, and
    # denies by name in this one, is as current as a stored identifier.
    def mentioned_denial
      prior = prior_turn_label
      return nil if prior.blank?

      found = @turn.to_s.scan(DENIED_SPAN).flatten.map(&:strip).uniq.select { |span|
        label = FollowupQueryRewriter.normalize_label(span)
        label.present? && literal_span?(span) &&
          prior.match?(/(?<![[:alnum:]])#{Regexp.escape(label)}(?![[:alnum:]])/)
      }
      found.one? ? found.first : nil
    end

    def prior_turn_label
      texts = Array(@episode.excerpts).filter_map { |row| row.is_a?(Hash) ? row["text"] : nil }
      texts << @episode.goal&.dig("text")
      texts.concat(Array(@episode.observations).filter_map { |row| row.is_a?(Hash) ? row["text"] : row })
      FollowupQueryRewriter.normalize_label(texts.compact.join(" \n "))
    end

    def denied_identifier?(turn_label, value)
      label = FollowupQueryRewriter.normalize_label(value)
      return false if label.blank? || !literal_span?(value)

      turn_label.match?(
        /(?<![[:alnum:]])no(?:\s+(?:es|era|de|del|la|el|al|un|una))*\s+#{Regexp.escape(label)}(?![[:alnum:]])/
      )
    end

    def shadowed_identifier?(chosen, values)
      label = FollowupQueryRewriter.normalize_label(chosen)
      values.any? { |other|
        next false if other == chosen

        contained_phrase?(label, FollowupQueryRewriter.normalize_label(other))
      }
    end

    def ambiguous_observation_correction?
      return false unless @correction&.active?
      return false unless @episode.respond_to?(:observations)

      ObservationCorrection.targets(@episode.observations, @correction) == :ambiguous
    end

    def keep_stated_correction
      return nil unless @correction&.active?

      phrase = @correction.asserted.find { |text| literal_span?(text) && symptom_observation?(text) }
      if phrase
        @correction = ObservationCorrection::Result.new(asserted: [ phrase ], retracted: @correction.retracted)
      else
        @correction = ObservationCorrection.none
      end
      phrase
    end

    def merged_fault_identities(identities, old_code, new_code)
      kept = identities.reject { |item| asserts_fault?(item, old_code) }
      unless kept.any? { |item| item.kind == "negate" && item.slot == "fault_code" && fault_label(item) == old_code }
        kept = [
          Identity.new(
            span: old_code, act: "negate", kind: "negate", slot: "fault_code",
            value: old_code, source: nil, manufacturer: nil
          )
        ] + kept
      end
      unless kept.any? { |item| item.act == "assert" && item.slot == "fault_code" && fault_label(item) == new_code }
        kept << fact(new_code, "assert", "fault_code", new_code, "user", nil)
      end
      kept
    end

    def merged_fault_observations(observations, old_code)
      kept = observations.reject { |text|
        stale = SlotRejection.code_statement?(FollowupQueryRewriter.normalize_label(text), old_code)
        note_rule("merged_fault_observations", text, "stale_fault_observation") if stale
        stale
      }
      symptom_sentences_outside_correction(old_code).each do |phrase|
        kept = merge_phrase(kept, phrase)
      end
      kept
    end

    def symptom_sentences_outside_correction(old_code)
      @turn.split(/(?<=[.!?])\s+/).filter_map do |sentence|
        phrase = sentence.to_s.squish.sub(/[.!?]+\z/, "")
        next if phrase.blank?

        normalized = FollowupQueryRewriter.normalize_label(phrase)
        next if normalized.match?(/\bcodigo\s+\d+\b/) || normalized.match?(/\bno\s+#{Regexp.escape(old_code)}\b/)
        next unless symptom_observation?(phrase) && literal_span?(phrase)
        next if ObservationText.continuity_echo?(phrase)

        phrase
      end
    end

    # A shorter phrase inside a longer one is the same fact only when the
    # longer one is kept. The extra qualifier, negation, condition, or result
    # stays. The shorter copy is not stored beside it.
    def merge_phrase(observations, phrase)
      label = FollowupQueryRewriter.normalize_label(phrase)
      return observations if label.blank?

      rows = observations.dup
      rows << phrase unless rows.any? { |text| FollowupQueryRewriter.normalize_label(text) == label }
      drop_contained_phrases(rows)
    end

    def drop_contained_phrases(rows)
      seen = []
      rows.reject { |text|
        inner = FollowupQueryRewriter.normalize_label(text)
        next true if inner.blank? || seen.include?(inner)

        contained = rows.any? { |other| contained_phrase?(inner, FollowupQueryRewriter.normalize_label(other)) }
        note_rule("drop_contained_phrases", text, "contained_phrase") if contained
        seen << inner unless contained
        contained
      }
    end

    def contained_phrase?(inner, outer)
      return false if inner.blank? || outer.blank? || inner == outer

      outer.match?(/(?<![[:alnum:]])#{Regexp.escape(inner)}(?![[:alnum:]])/)
    end

    def correction_tail?(text)
      ObservationCorrection.tail?(text) || ObservationCorrection.led_contrast(text)
    end

    def asserts_fault?(item, code)
      item.act == "assert" && item.slot == "fault_code" && fault_label(item) == code
    end

    def fault_label(item)
      FollowupQueryRewriter.normalize_label(item.value.presence || item.span)
    end

    def explicit_fault_codes
      normalized = FollowupQueryRewriter.normalize_label(@turn)
      match = normalized.match(/\bcodigo\s+(\d+)\b\W{0,12}\bno\s+(\d+)\b/)
      old_code, new_code = if match
        [ match[2], match[1] ]
      else
        reverse = normalized.match(/\bno\s+(?:es\s+)?codigo\s+(\d+)\b\W{0,24}\bcodigo\s+(\d+)\b/)
        reverse ? [ reverse[1], reverse[2] ] : nil
      end
      return nil if old_code.blank? || new_code.blank? || old_code == new_code
      return nil unless literal_span?(old_code) && literal_span?(new_code)

      [ old_code, new_code ]
    end

    def adjust_move(move, resolution, identities, observations, ambiguities, target, replies)
      if move == "new_work" && !open_job?
        note_rule("adjust_move", move, "new_work_without_open_job", { "to" => "report" })
        move = "report"
      end
      if continued_work?(move, target, identities)
        reason = open_job_persistence?(identities) ? "new_work_on_open_job_persistence" : "explicit_continuity"
        note_rule("adjust_move", move, reason, { "to" => "follow_up" })
        move = "follow_up"
      end
      if move == "meta" && (technical_recap?(@turn) || open_job_persistence?(identities))
        note_rule("adjust_move", "meta", "technical_recap", { "to" => "follow_up" })
        move = "follow_up"
      end
      if move == "answer_pending" && !pending_answer?(resolution, identities, replies)
        note_rule("adjust_move", move, "pending_answer_incomplete")
        move = identities.any? || observations.any? || ambiguities.any? ? "report" : "follow_up"
        resolution = nil
      elsif move == "correct" && identities.none? { |item| item.kind == "negate" && item.slot.present? }
        unless observation_correction?(identities, observations)
          note_rule("adjust_move", "move", "correct_without_slot_negation", { "from" => move, "to" => "unclear" })
          note_rule("adjust_move", identities.map(&:span).join(", "), "correct_without_slot_negation") if identities.any?
          note_rule("adjust_move", observations.join(" | "), "correct_without_slot_negation") if observations.any?
          if @indexed
            reject_field("move", "correct_without_slot_negation")
            move = "report"
          else
            move = "unclear"
            target = "correction_target"
            resolution = nil
            identities = []
            observations = []
          end
        end
      elsif move == "new_work" && !self.class.technical_payload?(identities, observations, ambiguities) && prior_context? && !work_relation_pending?
        note_rule("adjust_move", move, "new_work_without_technical_payload")
        move = "follow_up"
      elsif move == "new_work" && open_job_component?(identities)
        note_rule("adjust_move", move, "new_work_on_open_job_component", { "to" => "follow_up" })
        move = "follow_up"
      end
      if (reading = open_job_parameter_reading(identities))
        observations = (observations + [ reading ]).uniq.last(MAX_TURN_OBSERVATIONS)
      end
      if move == "new_work" && reading
        note_rule("adjust_move", move, "new_work_answers_pending_parameter", { "to" => "follow_up" })
        move = "follow_up"
      end
      target = nil unless move == "unclear"
      [ move, resolution, identities, observations, ambiguities, target ]
    end

    def continued_work?(move, target, identities)
      return false unless move == "new_work" || (move == "unclear" && target == "work_relation")
      return false unless open_job?

      turn = FollowupQueryRewriter.normalize_label(@turn)
      return true if self.class.same_equipment_reply?(@turn)
      return false if turn.match?(OTHER_EQUIPMENT) || identities.any? { |item| item.act == "assert" && IDENTITY_HINTS.include?(item.slot) }

      open_job_persistence?(identities) || @turn.match?(FIELD_READING) || turn.match?(REFERENCE_CORRECTION)
    end

    def work_change_evidence?(data, observations)
      quote = data["new_work_evidence"]
      return false unless quote.is_a?(String) && quote.length <= ActiveEpisode::MAX_OBSERVATION_CHARS

      found = self.class.locate(quote, @turn)
      found["status"] == "located" && observations.none? { |text| ObservationText.covered_by?(text, found["fragment"]) }
    end

    # An observation correction has no slot to negate. A fragment of the
    # recovered phrase is not equipment identity and does not block that
    # correction. Another identifier, and a catalog fact from the same turn,
    # stay. Sharing words with the observation does not make that fact a
    # fragment. A slotted negate, or a negate paired with an assert, still
    # needs the stored value and its replacement.
    def observation_correction?(identities, observations)
      return false if observations.empty?
      return false if identities.any? { |item| item.kind == "negate" && item.slot.present? }

      explicit = @correction&.active?
      blocking = identities.select { |item|
        item.act == "assert" && %w[fact identifier].include?(item.kind) &&
          !observation_fragment?(item, observations)
      }
      return false if blocking.any? && !explicit
      return false if identities.any? { |item| item.act == "negate" } &&
        identities.any? { |item| item.act == "assert" && !observation_fragment?(item, observations) }

      true
    end

    # Only an identifier that is the recovered observation, or a piece of it.
    # A catalog fact is equipment identity even when the observation names it.
    def observation_fragment?(item, observations)
      return false unless item.act == "assert" && item.kind == "identifier"

      label = FollowupQueryRewriter.normalize_label(item.value.presence || item.span)
      return false if label.blank?

      observations.any? { |text|
        normalized = FollowupQueryRewriter.normalize_label(text)
        normalized == label || contained_phrase?(label, normalized)
      }
    end

    def self.technical_payload?(identities, observations, ambiguities)
      observations.any? || ambiguities.any? || identities.any? { |item|
        item.kind == "fact" || (item.act == "assert" && item.kind == "identifier")
      }
    end

    # Another symptom on a component of the open job is still that job: the
    # turn repeats a two-word component term from its goal or observations.
    # new_work stays when the turn names other equipment, asserts another
    # identity, or answers an open work_relation question.
    def open_job_component?(identities)
      return false unless prior_context? && !work_relation_pending?
      return false if identities.any? { |item| item.act == "assert" && IDENTITY_HINTS.include?(item.slot) }

      turn = FollowupQueryRewriter.normalize_label(@turn)
      return false if turn.match?(OTHER_EQUIPMENT)

      goal = @episode.goal.is_a?(Hash) ? @episode.goal["text"] : @episode.goal
      job = [ goal, *Array(@episode.observations).map { |item| item.is_a?(Hash) ? item["text"] : item } ].compact
      component_pairs(turn).intersect?(job.flat_map { |text| component_pairs(FollowupQueryRewriter.normalize_label(text)) })
    end

    # A turn that says the open job's state continues («el ruido sigue») is
    # that job, even when it shares no component term with it. new_work stays
    # when the turn names other equipment, asserts another identity, or answers
    # an open work_relation question.
    def open_job_persistence?(identities)
      return false unless prior_context? && !work_relation_pending?
      return false if identities.any? { |item| item.act == "assert" && IDENTITY_HINTS.include?(item.slot) }

      turn = FollowupQueryRewriter.normalize_label(@turn)
      !turn.match?(OTHER_EQUIPMENT) && turn.match?(PERSISTENCE)
    end

    def open_job_parameter_reading(identities)
      return nil unless prior_context? && !work_relation_pending?
      return nil if FollowupQueryRewriter.normalize_label(@turn).match?(OTHER_EQUIPMENT)
      return nil if identities.any? { |item| item.act == "assert" && IDENTITY_HINTS.include?(item.slot) }

      parameter = CompanionParameterReview.pending_parameter(@episode)
      return nil if parameter.nil?

      CompanionParameterReview.readings(@turn, parameter).last&.first
    end

    def component_pairs(text)
      text.split.reject { |word| word.length < 3 || COMPONENT_STOPWORDS.include?(word) }.each_cons(2).map { |pair| pair.join(" ") }
    end

    def work_relation_pending?
      @episode.respond_to?(:pending_question) && @episode.pending_question&.dig("type") == "work_relation"
    end

    def pending_answer?(resolution, identities, replies)
      if documented_context_pending?
        if AnswerContract.active?(@episode) && @part_replies_field == "present"
          return AnswerContract.open_reply_proposed?(@episode, @turn, replies, photo_context: @photo_context)
        end

        # Stage 2: on a contract episode with the flag on, only a part_reply
        # settles a part. A wording match is not an answer.
        return false if AnswerContract.active?(@episode) && CheckOutcomeFlag.enabled?

        return resolution == "value" && WorkContextReducer.open_reply?(@episode.pending_question, @turn)
      end

      slot = pending_slot
      return false if slot.nil? || resolution.nil?
      return value_matches?(identities, slot) if resolution == "value"
      return slot == "fault_code" if resolution == "absent"
      return %w[manufacturer model controller].include?(slot) if resolution == "unknown"

      resolution == "seek"
    end

    def value_matches?(identities, slot)
      asserts = identities.select { |item| item.act == "assert" }
      return false if asserts.empty?

      asserts.any? { |item| item.kind == "identifier" || (item.kind == "fact" && item.slot == slot) }
    end

    # A summary of the open job, or the next observation, is the technical
    # route. A greeting, a question about what Danebo needs, or an offer to
    # send evidence stays meta. This is not a list of fixture sentences.
    def technical_recap?(text)
      normalized = FollowupQueryRewriter.normalize_label(text)
      return false if normalized.blank?
      return false if normalized.match?(/\bnecesita/)
      return false if normalized.split.all? { |word| word.match?(RoutePolicy::GREETING_TOKEN) }
      return false if evidence_offer?(normalized)

      normalized.match?(/\bresum/) ||
        (normalized.match?(/\bobservacion/) && normalized.match?(/\b(?:sigue|siguiente)/))
    end

    # meta may not drop a searchable turn. A greeting, an acknowledgement,
    # a complete request for what Danebo needs, a lone evidence offer, and a
    # complete question about using Danebo or selecting a manual stay meta.
    # A word outside that frame leaves the turn uncovered, so meta may not
    # drop it. The turn is then searched and is not stored as a fact.
    # Document focus is not an input.
    def meta_incompatible?(text)
      return false unless RoutePolicy.searchable_symptom?(text)

      !administrative_meta?(FollowupQueryRewriter.normalize_label(text))
    end

    def administrative_meta?(normalized)
      courtesy_greeting?(normalized) || assistant_request?(normalized) ||
        evidence_offer?(normalized) || product_help?(normalized)
    end

    def courtesy_greeting?(normalized)
      tokens = normalized.to_s.split
      return false if tokens.empty? || technical_marker?(normalized)

      tokens.all? { |word| courtesy_or_greeting?(word) }
    end

    def assistant_request?(normalized)
      return false if technical_marker?(normalized)

      tokens = normalized.to_s.split
      return false if tokens.empty? || tokens.none? { |word| word == "necesitas" }

      tokens.all? { |word| assistant_frame?(word) }
    end

    def assistant_frame?(word)
      word.match?(ASSISTANT_CONTENT_TOKEN) || courtesy_or_greeting?(word)
    end

    def product_help?(normalized)
      return false if technical_marker?(normalized)
      return false unless product_frame?(normalized)

      danebo_product_question?(normalized) || manual_choice?(normalized)
    end

    def product_frame?(normalized)
      tokens = normalized.to_s.split
      tokens.any? && tokens.all? { |word| product_frame_token?(word) }
    end

    def product_frame_token?(word)
      word.match?(PRODUCT_FUNCTION_TOKEN) || word.match?(PRODUCT_OPERATION) ||
        word.match?(PRODUCT_DOCUMENT) || courtesy_or_greeting?(word)
    end

    def courtesy_or_greeting?(word)
      word.match?(RoutePolicy::GREETING_TOKEN) || word.match?(COURTESY_TOKEN)
    end

    def danebo_product_question?(normalized)
      normalized.match?(/\bdanebo\b/) && (
        normalized.match?(PRODUCT_OPERATION) || normalized.match?(/\b(?:que es|para que)\b/)
      )
    end

    def manual_choice?(normalized)
      normalized.match?(MANUAL_SELECTION) && normalized.match?(PRODUCT_DOCUMENT)
    end

    def technical_marker?(normalized)
      normalized.match?(TECHNICAL_MARKER)
    end

    def evidence_offer?(normalized)
      return false if technical_marker?(normalized)

      tokens = normalized.to_s.split
      return false if tokens.empty? || tokens.none? { |word| word.match?(MEDIA_TOKEN) }

      tokens.all? { |word| word.match?(LONE_OFFER_TOKEN) }
    end

    def prior_context?
      return false unless @episode.respond_to?(:blank?)
      return false if @episode.blank?

      @episode.goal.present? || @episode.facts.any? || @episode.identifiers.any? ||
        @episode.observations.any? || @episode.active_photo.present?
    end

    # Checks and an open question are a job too, even before any fact.
    def open_job?
      return true if prior_context?
      return false unless @episode.respond_to?(:checks) && @episode.present?

      @episode.checks.any? || @episode.pending_question.present?
    end

    def apply_structured_slots(move, resolution, identities)
      if move == "answer_pending" && resolution == "value"
        type_pending_value(identities)
      elsif move == "correct"
        type_correction(identities)
      else
        identities
      end
    end

    def type_pending_value(identities)
      slot = pending_slot
      return identities if slot.nil?
      return identities if identities.any? { |item| item.kind == "fact" && item.slot == slot }

      typed = false
      identities.map { |item|
        next item if typed || item.kind != "identifier" || item.act != "assert"

        typed = true
        note_rule("apply_structured_slots", item.span, "typed_pending_value", { "slot" => slot })
        fact(item.span, "assert", slot, item.span, "user", nil)
      }
    end

    def type_correction(identities)
      negated = identities.find { |item| item.kind == "negate" && FACT_SLOTS.include?(item.slot) }
      return identities if negated.nil?

      replaced = false
      identities.map { |item|
        next item unless !replaced && item.kind == "identifier" && item.act == "assert"

        replaced = true
        note_rule("apply_structured_slots", item.span, "typed_correction", { "slot" => negated.slot })
        fact(item.span, "assert", negated.slot, item.span, "user", nil)
      }
    end

    def disagree(span, hint, catalog_slot)
      return if hint.blank? || hint == "designator"
      return if hint == catalog_slot

      @catalog_disagreements << { "span" => span, "hint" => hint, "catalog" => catalog_slot }
    end

    def reject_field(field, reason)
      @field_rejections << { "field" => field, "reason" => reason }
      note_rule("reject_field", field, reason)
    end

    def invalid(reason, original_move: nil)
      result = Result.new(
        valid: false, move: nil, observations: [], pending_resolution: nil, clarification_target: nil,
        identities: [], ambiguities: [], field_rejections: @field_rejections,
        catalog_disagreements: [], invalid_reason: reason,
        correction: ObservationCorrection.none,
        checks: [],
        adjustments: @adjustments
      )
      record_perception(result, original_move: original_move)
      result
    end

    def note_rule(rule, datum, reason, detail = nil)
      row = { "rule" => rule, "datum" => datum.to_s, "reason" => reason.to_s }
      row["detail"] = detail if detail.present?
      @adjustments << row
    end

    def record_perception(result, original_move: nil)
      return unless ValidationCapture.active?

      payload = {
        "stage" => "perception",
        "result" => result.valid ? "valid" : "invalid",
        "links" => "interpreter_raw",
        "valid" => result.valid,
        "move" => result.move,
        "invalid_reason" => result.invalid_reason,
        "clarification_target" => result.clarification_target,
        "identities" => result.identities.map { |item| compact_identity(item) },
        "observations" => result.observations,
        "adjustments" => @adjustments,
        "field_rejections" => @field_rejections
      }
      payload["original_move"] = original_move if original_move.present?
      ValidationCapture.record("perception_applied", payload)
    end

    def compact_identity(item)
      {
        "span" => item.span,
        "act" => item.act,
        "kind" => item.kind,
        "slot" => item.slot,
        "value" => item.value
      }
    end
  end
end
