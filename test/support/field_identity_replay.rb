# frozen_string_literal: true

# One case, with its state carried between turns. The separate validator probes
# simulate malformed tool output so the guard is exercised even if Haiku is exact.
module FieldIdentityReplay
  TURNS = [
    [ "La compuerta quedó abierta. En el historial apareció la alarma BX27.", "BX27" ],
    [ "En otro ciclo volvió a detenerse. El historial registró la alarma A32.4.", "A32.4" ],
    [ "Sigue igual. Hoy, sin cambiar el equipo, apareció la alarma CF-05 en el historial.", "CF-05" ],
    [ "Después la compuerta cerró. El código de falla que quedó registrado fue DX  08.", "DX  08" ]
  ].freeze

  MEMORY_TURNS = [
    [ "El controlador es GECB. La compuerta se detuvo. El historial registró la alarma BX27.",
      { "controller" => "GECB", "fault_code" => "BX27", "candidates" => [], "prior_faults" => [], "route" => "ready" } ],
    [ "El controlador es TCBC. La compuerta volvió a detenerse.",
      { "controller" => "GECB", "fault_code" => "BX27", "candidates" => [ "TCBC" ], "prior_faults" => [], "route" => "clarify_first" } ],
    [ "Revisé la placa. El controlador no es GECB, es TCBC.",
      { "controller" => "TCBC", "fault_code" => "BX27", "candidates" => [], "prior_faults" => [], "route" => "ready" } ],
    [ "En otro ciclo volvió a detenerse. El historial registró una nueva alarma A32.4.",
      { "controller" => "TCBC", "fault_code" => "A32.4", "candidates" => [], "prior_faults" => [ "BX27" ], "route" => "ready" } ],
    [ "Anoté GECB como controlador.",
      { "controller" => "TCBC", "fault_code" => "A32.4", "candidates" => [ "GECB" ], "prior_faults" => [ "BX27" ], "route" => "clarify_first" } ],
    [ "Confirmo GECB.",
      { "controller" => "GECB", "fault_code" => "A32.4", "candidates" => [], "prior_faults" => [ "BX27" ], "route" => "ready" } ]
  ].freeze

  PROBES = [
    [ "En el historial figura BX27.", "BX2" ],
    [ "En el historial figura A32.4.", "A32" ],
    [ "En el historial figura CF‑05.", "CF" ],
    [ "En el historial figura CF‑05.", "05" ],
    [ "En el historial figura X05.", "05" ]
  ].freeze

  module_function

  def run(directory, turns: TURNS)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    episode = Rag::ActiveEpisode.open(correlation_id: "identity-replay", now: Time.current)
    session = FieldCases::TurnContext.new(conversation_history: [])
    live = turns.map.with_index(1) do |(message, expected), index|
      cid = "text:#{SecureRandom.uuid}"
      applied = nil
      result = nil
      route = nil
      events = Rag::ValidationCapture.capture do
        result = Rag::TurnInterpreter.call(turn: message, episode:, viewer_account: nil, correlation_id: cid, session:)
        if result.perception&.valid
          Rag::ValidationCapture.with_turn(cid) do
            route = Rag::RoutePolicy.call(previous: episode, perception: result.perception, focus_count: 0, turn: message)
            applied = Rag::WorkContextReducer.apply!(episode:, perception: result.perception, decision: route, turn: message,
              correlation_id: cid, now: Time.current)
          end
        end
      end
      session.conversation_history += [ { "role" => "user", "content" => message } ]
      if route&.clarification.present?
        session.conversation_history += [ { "role" => "assistant", "content" => route.clarification } ]
      end
      episode = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(applied.to_h))) if applied
      path = directory.join("turn-#{index}")
      write_json(path, "capture", Rag::ValidationCapture.export_capture(events, path, run_id: cid))
      write_json(path, "reloaded_state", episode.to_h)
      raw = events.reverse.find { |event| event["kind"] == "interpreter_raw" }&.fetch("tool_input", nil)
      fault = result.perception&.facts&.find { |item| item.slot == "fault_code" }&.value
      row = {
        "expected" => expected, "raw" => raw&.fetch("identities", nil), "accepted" => fault,
        "stored" => episode.fact("fault_code")&.fetch("value", nil), "status" => result.status, "error" => result.error_reason,
        "input_tokens" => result.input_tokens, "output_tokens" => result.output_tokens
      }
      if expected.is_a?(Hash)
        observed = memory_state(episode, route)
        row.merge("memory" => observed, "clarification" => route&.clarification, "passed" => applied.present? && expected == observed)
      else
        row.merge("passed" => fault == expected && episode.fact("fault_code")&.fetch("value", nil) == expected.squish)
      end
    end
    probes = PROBES.map { |message, proposed| probe(message, proposed) }
    result = {
      "model" => Rag::TurnInterpreter::MODEL_ID,
      "validator_sha256" => Digest::SHA256.file(Rails.root.join("app/services/rag/numbered_perception.rb")).hexdigest,
      "identity_evidence_sha256" => Digest::SHA256.file(Rails.root.join("app/services/rag/identity_evidence.rb")).hexdigest,
      "live" => live, "validator_probes" => probes, "passed" => (live + probes).all? { |row| row.fetch("passed") }
    }
    write_json(directory, "summary", result)
    result
  end

  def memory_state(episode, route)
    {
      "controller" => episode.fact("controller")&.dig("value"),
      "fault_code" => episode.fact("fault_code")&.dig("value"),
      "candidates" => episode.conflicts.filter_map { |row| row["candidate"] },
      "prior_faults" => Array(episode.to_h["prior_faults"]).pluck("value"),
      "route" => route&.decision
    }
  end

  def probe(message, proposed)
    raw = {
      "move" => "report", "clarification_target" => nil, "replies" => [], "checks" => [], "observations" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 },
      "new_work_evidence" => -1, "search" => [],
      "identities" => [ { "span" => proposed, "act" => "assert", "slot_hint" => "fault_code" } ]
    }
    spans = Rag::TurnSpans.new(message)
    indexed = Rag::NumberedPerception.new(raw, spans:, episode: Rag::ActiveEpisode.new, turn: message, explicit_case: true)
    {
      "message" => message, "proposed" => proposed, "accepted" => indexed.payload.fetch("assertions"),
      "observations" => indexed.payload.fetch("observations"), "field_drops" => indexed.field_drops,
      "passed" => indexed.payload.fetch("assertions").empty? && indexed.payload.fetch("observations").include?(message.delete_suffix("."))
    }
  end

  def write_json(directory, name, value)
    FileUtils.mkdir_p(directory)
    File.write(directory.join("#{name}.json"), JSON.pretty_generate(value))
  end
end
