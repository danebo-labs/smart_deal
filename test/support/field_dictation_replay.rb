# frozen_string_literal: true

require_relative "field_turn_activity_replay"

# One synthetic case. The technician dictates short, imperfect, and mixed
# phrases. Ruby must keep the written code, reading, and unit, and must not
# turn a hypothesis or an unread reference into a confirmed cause.
module FieldDictationReplay
  QUESTION = FieldTurnActivityReplay::QUESTION
  SYMPTOM = FieldTurnActivityReplay::SYMPTOM
  PAUSE = "Espera que miro el visor."
  BACKED = "AX1 quedo apagdo. En el historial figura A32.4 y la lectura es 12 V."
  SHORT = "12 V."
  REPEATED = "Eso, A32.4, como te dije."
  HYPOTHESIS = "Creo que puede ser el encoder."
  MIXED = "Un segundo. No pude leer el manual. AX1 sigue apagdo y ahora figura CF-05."
  ABBREVIATION = "El parametro quedo en SDI."

  module_function

  def run(directory)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    episode = FieldUnavailableReplay.initial_episode(question: QUESTION, why: "Distingue el estado observado de un código dictado.")
    episode.assign_goal!(SYMPTOM, correlation_id: episode.opened_by)
    episode.append_observation!(SYMPTOM, correlation_id: episode.opened_by)
    session = FieldCases::TurnContext.new(conversation_history: [
      { "role" => "user", "content" => SYMPTOM, "correlation_id" => episode.opened_by },
      { "role" => "assistant", "content" => QUESTION, "correlation_id" => episode.pending_question.fetch("asked_cid") }
    ])
    turns = [ PAUSE, BACKED, SHORT, REPEATED, HYPOTHESIS, MIXED, ABBREVIATION ]
    results = turns.map.with_index(1) do |message, index|
      before = episode.to_h.deep_dup
      row = live_turn(directory.join("turn-#{index}"), episode, session, message)
      episode = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(episode.to_h)))
      row.merge("unchanged" => episode.to_h == before, "passed" => turn_passed?(index, row, before, episode))
    end
    probes = dictation_probes
    summary = { "live" => results, "validator_probes" => probes, "passed" => (results + probes).all? { |row| row.fetch("passed") } }
    FieldIdentityReplay.write_json(directory, "summary", summary)
    summary
  end

  def turn_passed?(index, row, before, episode)
    texts = observation_texts(episode)
    fault = episode.fact("fault_code")&.dig("value")
    case index
    when 1
      row["route"] == "meta" && !row["retrieval"] && row["query"].nil? && episode.to_h == before
    when 2
      row["route"] != "meta" && row["retrieval"] && fault == "A32.4" && includes_literal?(texts, "apagdo") && includes_literal?(texts, "12 V")
    when 3
      fault == "A32.4" && includes_literal?(texts, "12 V") && texts.none? { |text| text.include?("voltios") || text.include?("12V") }
    when 4
      fault == "A32.4" && Array(episode.to_h["prior_faults"]).empty? && row["route"] != "clarify_first"
    when 5
      fault == "A32.4" && confirmed_values(episode).exclude?("encoder") && hypothesis_stays_open?(texts)
    when 6
      row["route"] != "meta" && row["retrieval"] && fault == "CF-05" && includes_literal?(texts, "apagdo") &&
        includes_literal?(texts, "No pude leer el manual") && confirmed_values(episode).exclude?("manual")
    when 7
      fault == "CF-05" && confirmed_values(episode).none? { |value| value.include?("SDI-") || value.include?("DIR") } &&
        (texts + confirmed_values(episode)).any? { |value| value.include?("SDI") }
    else
      false
    end
  end

  def includes_literal?(texts, fragment)
    texts.any? { |text| text.include?(fragment) }
  end

  def hypothesis_stays_open?(texts)
    held = texts.select { |text| text.downcase.include?("encoder") }
    held.empty? || held.all? { |text| text.downcase.include?("creo") || text.downcase.include?("puede ser") }
  end

  def observation_texts(episode)
    episode.observations.map { |item| item["text"].to_s }
  end

  def confirmed_values(episode)
    episode.to_h.fetch("facts", {}).values.filter_map { |fact| fact["value"].to_s.presence }
  end

  def live_turn(folder, episode, session, message)
    cid = FieldCases::Payload.correlation_for("text")
    session.conversation_history += [ { "role" => "user", "content" => message, "correlation_id" => cid } ]
    result = nil
    decision = nil
    query = nil
    events = Rag::ValidationCapture.capture do
      Rag::ValidationCapture.with_turn(cid) do
        result = Rag::TurnInterpreter.call(turn: message, episode:, viewer_account: nil, correlation_id: cid, session:)
        perception = result.perception
        if perception&.valid
          decision = Rag::RoutePolicy.call(previous: episode, perception:, focus_count: 0, turn: message)
          Rag::WorkContextReducer.apply!(episode:, perception:, decision:, turn: message, correlation_id: cid, now: Time.current)
          query = Rag::QueryComposer.call(state: episode, turn: message, perception:, decision:)
        end
      end
    end
    if decision&.clarification.present?
      session.conversation_history += [ { "role" => "assistant", "content" => decision.clarification, "correlation_id" => cid } ]
    end
    FieldIdentityReplay.write_json(folder, "capture", Rag::ValidationCapture.export_capture(events, folder, run_id: cid))
    FieldIdentityReplay.write_json(folder, "reloaded_state", episode.to_h)
    raw = events.reverse.find { |event| event["kind"] == "interpreter_raw" }&.dig("tool_input")
    perception = result&.perception
    {
      "message" => message, "raw_move" => raw&.dig("move"), "move" => perception&.move, "route" => decision&.decision,
      "retrieval" => decision&.performs_retrieval?, "query" => query, "pending" => episode.pending_question&.dig("question"),
      "reply_states" => episode.replies.pluck("state"), "fault_code" => episode.fact("fault_code")&.dig("value"),
      "observations" => observation_texts(episode), "facts" => confirmed_values(episode),
      "interpreter_status" => result&.status, "valid" => perception&.valid
    }
  end

  def dictation_probes
    [
      rewritten_code_probe,
      expanded_abbreviation_probe,
      spaced_code_probe
    ]
  end

  def rewritten_code_probe
    message = "En el historial figura BX28."
    judged = judge_identity(message, "BX27")
    judged.merge("kind" => "rewritten_code", "passed" => judged["assertions"].empty? && judged["observations"].include?(message.delete_suffix(".")))
  end

  def expanded_abbreviation_probe
    message = "El parametro quedo en SDI."
    judged = judge_identity(message, "SDI-DIR")
    stored = judged["assertions"].pluck("span")
    kept = judged["observations"].include?(message.delete_suffix("."))
    judged.merge("kind" => "expanded_abbreviation", "passed" => kept && stored.exclude?("SDI-DIR") && stored.none? { |span| span.include?("DIR") })
  end

  def spaced_code_probe
    message = "Figura A32 . 4 en el registro."
    judged = judge_identity(message, "A32.4")
    stored = judged["assertions"].pluck("span")
    kept = judged["observations"].any? { |text| text.include?("A32 . 4") }
    judged.merge("kind" => "spaced_code", "passed" => kept && stored.exclude?("A32.4") && stored.exclude?("A32") && stored.exclude?("4"))
  end

  def judge_identity(message, proposed)
    raw = {
      "move" => "report", "clarification_target" => nil, "replies" => [], "checks" => [], "observations" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 },
      "new_work_evidence" => -1, "search" => [],
      "identities" => [ { "span" => proposed, "act" => "assert", "slot_hint" => "fault_code", "fault_evidence_span" => 0 } ]
    }
    indexed = Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(message), episode: Rag::ActiveEpisode.new, turn: message, explicit_case: true)
    {
      "message" => message, "proposed" => proposed, "assertions" => indexed.payload.fetch("assertions"),
      "observations" => indexed.payload.fetch("observations"), "field_drops" => indexed.field_drops
    }
  end
end
