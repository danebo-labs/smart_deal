# frozen_string_literal: true

require "test_helper"

class Rag::IndexedComprehensionOwnerTest < ActiveSupport::TestCase
  class InterpreterDouble
    attr_reader :requests, :system_prompt, :move_enum

    def initialize(&payload)
      @payload = payload
      @requests = []
    end

    def converse(params)
      request = JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      @requests << request
      schema = params.dig(:tool_config, :tools, 0, :tool_spec, :input_schema, :json)
      @system_prompt = params.dig(:system, 0, :text)
      @move_enum = schema.dig(:properties, :move, :enum)
      input = @payload.call(request.dig("work_context", "spans"))
      unless input.key?("new_work_evidence")
        input["new_work_evidence"] = -1 if schema.dig(:properties, :new_work_evidence, :type) == "integer"
        input["new_work_evidence"] = nil unless input.key?("new_work_evidence")
      end
      block = { "tool_use" => { "name" => "turn_perception", "input" => input } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
  end

  test "an indexed report with an empty observation list stays empty" do
    episode, client, events = interpret("AX1 está cerrado") do
      numbered(identities: [ identity("AX1", "mention") ])
    end

    assert_equal 1, client.requests.size
    assert_empty applied(events).fetch("observations")
    assert_empty episode.observations
  end

  test "a continued symptom keeps the supplied follow up move" do
    episode, client, events = interpret("Ahora BX2 no responde") { numbered(move: "follow_up") }

    assert_equal 1, client.requests.size
    assert_equal "follow_up", applied(events).fetch("move")
    assert_equal "query:seed", episode.opened_by
  end

  test "a pause preserves the open check and the known symptom without a retrieval query" do
    symptom = "La compuerta se detiene antes de terminar el ciclo."
    question = "¿Qué indicaba AX1 cuando se detuvo?"
    episode, client, events = interpret("Voy llegando, dame un momento.", question: question, observation: symptom) do
      numbered(move: "meta")
    end

    assert_equal 1, client.requests.size
    route = events.find { |event| event["kind"] == "route_decision" }
    assert_equal [ "meta", false ], route.values_at("route", "retrieval")
    assert_nil events.find { |event| event["kind"] == "effective_query" }.fetch("composed")
    assert_equal question, episode.pending_question.fetch("question")
    assert_equal [ "p1" ], Rag::AnswerContract.open_parts(episode).pluck("id")
    assert_equal [ symptom ], episode.observations.pluck("text")
    assert_empty episode.replies
    assert_empty episode.excerpts
  end

  test "an unavailable answer with an opening pause is retained even if the tool selects meta" do
    absence = "No tengo el registro anterior."
    turn = "Dame un momento. #{absence}"
    episode, client, events = interpret(turn, question: "¿Qué valor indica el registro anterior?") do |spans|
      numbered(move: "meta", replies: [ { "part_id" => "p1", "state" => "unknown", "spans" => [ index(spans, absence) ], "missing" => [] } ])
    end

    assert_equal 1, client.requests.size
    assert_equal "answer_pending", applied(events).fetch("move")
    assert_includes field_drops(events).pluck("reason"), "meta_with_bound_reply"
    assert_equal "unknown", Rag::AnswerContract.part_state(episode, "p1")
    assert_equal absence, Rag::AnswerContract.reply_slice(episode.replies.sole, turn)
  end

  test "a confirmed equipment identity remains a report even if the tool selects meta" do
    episode, client, events = interpret("Un segundo. El controlador es GECB.") do
      numbered(move: "meta", identities: [ { "span" => "GECB", "act" => "assert", "slot_hint" => "controller" } ])
    end

    assert_equal 1, client.requests.size
    assert_equal "report", applied(events).fetch("move")
    assert_includes field_drops(events).pluck("reason"), "meta_with_technical_evidence"
    assert_equal "GECB", episode.fact("controller").fetch("value")
  end

  # Production case 105 (2026-12-11): «V3-F16L» stayed an untyped identifier,
  # so the drive's fault listing was never searched and the turn abstained.
  test "a drive written with a hyphen is the catalog controller the technician named" do
    episode, = interpret("Estoy con un equipo Kone Monospace con V3-F16L.") do
      numbered(identities: [ { "span" => "V3-F16L", "act" => "assert", "slot_hint" => "controller" } ])
    end

    assert_equal "V3F16L", episode.fact("controller").fetch("value")
    assert_equal "user", episode.fact("controller").fetch("source")
  end

  # Pilot case 107 (2026-12-12): the interpreter took «V3F16L» for the model.
  # It stayed an untyped identifier, the job had no equipment of its own and
  # the drive's fault listing was never read.
  test "a drive the interpreter took for the model is the controller its catalog entry documents" do
    episode, = with_drive_listing do
      interpret("Estoy viendo un equipo Monspace con V3F16L.") do
        numbered(identities: [ { "span" => "V3F16L", "act" => "assert", "slot_hint" => "model" } ])
      end
    end

    assert_equal %w[known V3F16L user], episode.fact("controller").values_at("status", "value", "source")
    assert_not_equal "known", episode.fact("model")&.dig("status")
  end

  test "a label of a whole lift's manual is not taken for a controller" do
    episode, = with_drive_listing(role: "equipment") do
      interpret("Estoy viendo un equipo Monspace con V3F16L.") do
        numbered(identities: [ { "span" => "V3F16L", "act" => "assert", "slot_hint" => "designator" } ])
      end
    end

    assert_not_equal "known", episode.fact("controller")&.dig("status")
    assert_includes episode.identifiers.pluck("value"), "V3F16L"
  end

  # Pilot case 107: «el código de error 118 y el subcódigo 2031». The second
  # label was promoted to the fault and the search asked for «error 2031».
  test "a label read with the fault stays a mention and the asserted one is the fault" do
    turn = "Veo el código de error 118 y el subcódigo 2031 en el display."
    episode, _client, events = interpret(turn) do |spans|
      numbered(observations: [ 0 ], identities: [
        { "span" => "118", "act" => "assert", "slot_hint" => "fault_code", "fault_evidence_span" => 0 },
        { "span" => "2031", "act" => "mention", "slot_hint" => "fault_code" }
      ])
    end

    assert_equal "118", episode.fact("fault_code").fetch("value")
    assert_includes field_drops(events).pluck("reason"), "accompanying_fault_label"
    assert_includes episode.observations.pluck("text").join(" "), "2031"
  end

  test "two labels asserted for one fault keep the first, whatever levels the manual has" do
    episode, = interpret("Se detiene apenas arranca y muestra el error 120, subcódigo 2025.") do
      numbered(observations: [ 0 ], identities: [
        { "span" => "120", "act" => "assert", "slot_hint" => "fault_code" },
        { "span" => "2025", "act" => "assert", "slot_hint" => "fault_code" }
      ])
    end

    assert_equal "120", episode.fact("fault_code").fetch("value")
  end

  test "two labels the statement promotes keep the first as the fault" do
    episode, = interpret("El variador no arranca, marca 110 y abajo 2014.") do
      numbered(observations: [ 0 ], identities: [
        { "span" => "110", "act" => "mention", "slot_hint" => "fault_code" },
        { "span" => "2014", "act" => "mention", "slot_hint" => "fault_code" }
      ])
    end

    assert_equal "110", episode.fact("fault_code").fetch("value")
  end

  test "the same code written two ways is one fault and no label is set aside" do
    episode, _client, events = interpret("En el display veo la falla 103 con el código 1002.") do
      numbered(observations: [ 0 ], identities: [
        { "span" => "falla 103", "act" => "assert", "fault_evidence_span" => 0 },
        { "span" => "103", "act" => "mention", "slot_hint" => "fault_code" }
      ])
    end

    assert_equal "103", episode.fact("fault_code").fetch("value")
    assert_not_includes field_drops(events).pluck("reason"), "accompanying_fault_label"
  end

  test "a mixed report preserves the answered check and the separately reported literal code" do
    result = "AX1 quedó apagado."
    event = "El historial registró la alarma CF-05."
    turn = "Espera un momento. #{result} #{event}"
    episode, client, events = interpret(turn, question: "¿Cómo quedó AX1?") do |spans|
      reading = index(spans, result)
      alarm = index(spans, event)
      numbered(move: "meta", observations: [ reading, alarm ],
        identities: [ { "span" => "CF-05", "act" => "assert", "slot_hint" => "fault_code", "fault_evidence_span" => alarm } ],
        replies: [ { "part_id" => "p1", "state" => "complete", "spans" => [ reading ], "missing" => [] } ])
    end

    assert_equal 1, client.requests.size
    assert_equal "answer_pending", applied(events).fetch("move")
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p1")
    assert_equal result, Rag::AnswerContract.reply_slice(episode.replies.sole, turn)
    assert_equal "CF-05", episode.fact("fault_code").fetch("value")
  end

  test "a valid correction replaces the identity and an incomplete one is dropped" do
    turn = "No es AX1, es BX2."
    corrected, accepted, valid_events = interpret(turn) do
      numbered(move: "correct", identities: [ identity("AX1", "negate"), identity("BX2", "assert") ])
    end
    unchanged, repaired, invalid_events = interpret(turn) do
      numbered(move: "correct", identities: [ identity("BX2", "assert") ])
    end

    assert_equal 1, accepted.requests.size
    assert_empty invalid(valid_events)
    assert_equal [ "BX2" ], corrected.identifiers.pluck("value")
    assert_equal 1, repaired.requests.size
    assert_empty invalid(invalid_events)
    assert_equal [ { "field" => "move", "reason" => "correct_without_identity_pair" } ], field_drops(invalid_events)
    assert_equal "report", applied(invalid_events).fetch("move")
    assert_equal [ "AX1" ], unchanged.identifiers.pluck("value")
  end

  test "an indexed correction with reversed roles is repaired before asking to confirm the reported identity" do
    recorded = { "span" => "GECB", "act" => "assert", "slot_hint" => "controller" }
    prior = { "span" => "TCBC", "act" => "assert", "slot_hint" => "controller" }
    outputs = [ numbered(move: "correct", identities: [ recorded.merge("act" => "negate"), prior ]),
                numbered(identities: [ recorded ]) ]

    episode, client, events = interpret("Anoté GECB como controlador.", confirmed_controller: "TCBC") { outputs.shift }

    assert_equal 2, client.requests.size
    assert_includes invalid(events).first.fetch("reasons").pluck("reason"), "correction_roles_unresolved"
    assert_equal "TCBC", episode.fact("controller").fetch("value")
    assert_equal "GECB", episode.conflicts.sole.fetch("candidate")
    assert_equal "GECB", episode.pending_question.fetch("identity_candidate")
  end

  test "a literal mention in an incomplete correction remains a candidate for confirmation" do
    episode, client, events = interpret("Anoté GECB como controlador.", confirmed_controller: "TCBC") do
      numbered(move: "correct", identities: [ { "span" => "GECB", "act" => "mention", "slot_hint" => "controller" } ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal "TCBC", episode.fact("controller").fetch("value")
    assert_equal "GECB", episode.conflicts.sole.fetch("candidate")
    assert_equal "GECB", episode.pending_question.fetch("identity_candidate")
  end

  test "an invalid event index is repaired before promoting the newly observed code" do
    alarm = { "span" => "BX27", "act" => "assert" }
    outputs = [ numbered(identities: [ alarm.merge("fault_evidence_span" => 999) ]),
                numbered(identities: [ alarm.merge("fault_evidence_span" => 0) ]) ]

    episode, client, events = interpret("El historial registró BX27.") { outputs.shift }

    assert_equal 2, client.requests.size
    assert_includes invalid(events).first.fetch("reasons").pluck("reason"), "invalid_fault_evidence_span"
    assert_equal "BX27", episode.fact("fault_code").fetch("value")
  end

  test "new work uses a numbered technician declaration and drops when it is absent" do
    declaration = "Ahora estoy en otro equipo."
    symptom = "BX2 se detuvo."
    opened, accepted, valid_events = interpret("#{declaration} #{symptom}") do |spans|
      numbered(move: "new_work", new_work_evidence: index(spans, declaration), observations: [ index(spans, symptom) ])
    end
    continued, repaired, invalid_events = interpret(symptom) do |spans|
      numbered(move: "new_work", new_work_evidence: -1, observations: [ index(spans, symptom) ])
    end

    assert_equal 1, accepted.requests.size
    assert_empty invalid(valid_events)
    assert_equal "new_work", applied(valid_events).fetch("move")
    assert_equal "query:current", opened.opened_by
    assert_empty opened.identifiers
    assert_equal [ symptom ], opened.observations.pluck("text")
    assert_equal 1, repaired.requests.size
    assert_empty invalid(invalid_events)
    assert_equal [ { "field" => "move", "reason" => "new_work_without_evidence" } ], field_drops(invalid_events)
    assert_equal "follow_up", applied(invalid_events).fetch("move")
    assert_equal "query:seed", continued.opened_by
    assert_equal [ symptom ], continued.observations.pluck("text")
  end

  test "meta carrying an indexed observation is dropped and the observation stays" do
    text = "AX1 está cerrado."
    episode, client, events = interpret(text) do |spans|
      numbered(move: "meta", observations: [ index(spans, text) ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal [ { "field" => "move", "reason" => "meta_with_observations_or_checks" } ], field_drops(events)
    assert_equal "report", applied(events).fetch("move")
    assert_equal [ text ], episode.observations.pluck("text")
  end

  test "an unanswered pending reply is one call and keeps the observation" do
    question = "¿Qué estado muestra AX1?"
    episode, client, events = interpret("ZX3 se detuvo", question: question) do |spans|
      numbered(move: "answer_pending", observations: [ index(spans, "ZX3 se detuvo") ], replies: [
        { "part_id" => "p1", "state" => "unanswered", "spans" => [], "missing" => [] }
      ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal [ { "field" => "move", "reason" => "answer_pending_without_reply" } ], field_drops(events)
    assert_equal "report", applied(events).fetch("move")
    assert_equal [ "ZX3 se detuvo" ], episode.observations.pluck("text")
    assert_empty episode.replies
    assert_equal question, episode.pending_question.fetch("question")
  end

  test "an unclear turn without a target is one call" do
    _episode, client, events = interpret("ZX3") { numbered(move: "unclear", clarification_target: nil) }

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal [ { "field" => "clarification_target", "reason" => "unclear_without_target" } ], field_drops(events)
    assert_equal "report", applied(events).fetch("move")
  end

  test "an indexed measurement keeps the technician's unit" do
    text = "medí 24 V en AX1"
    episode, client, events = interpret(text) do |spans|
      numbered(observations: [ index(spans, text) ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal [ text ], episode.observations.pluck("text")
  end

  test "out of range supersedes is dropped without another model call" do
    turn = "BX2 marcaba 4 V"
    prior = "AX1 marcaba 4 V"
    reloaded, interpreter, events = interpret(turn, observation: prior) do |spans|
      span = index(spans, turn)
      numbered(observations: [ span ], supersedes: [
        { "span" => span, "prior" => 1 },
        { "span" => span + 1, "prior" => 0 }
      ])
    end

    assert_equal [ { "index" => 0, "text" => prior } ], interpreter.requests.sole.dig("work_context", "observations")
    assert_empty invalid(events)
    assert_equal %w[prior_observation_out_of_range observation_span_not_selected], field_drops(events).pluck("reason")
    assert_equal [ prior, turn ], reloaded.observations.pluck("text")
  end

  test "non integer supersedes triggers one shape repair" do
    turn = "BX2 marcaba 4 V"
    prior = "AX1 marcaba 4 V"
    calls = 0
    reloaded, interpreter, events = interpret(turn, observation: prior) do |spans|
      span = index(spans, turn)
      calls += 1
      numbered(observations: [ span ], supersedes: [ { "span" => span, "prior" => calls == 1 ? "0" : 0 } ])
    end

    assert_equal 2, interpreter.requests.size
    assert_equal [ { "field" => "supersedes[0]", "reason" => "invalid_shape" } ], invalid(events).sole.fetch("reasons")
    assert_equal [ turn ], reloaded.observations.pluck("text")
  end

  test "repair preserves a validated check status for the same evidence" do
    unverified = "No se verificó AX1 ni BX2."
    technician = "ZX3 respondió."
    calls = 0
    reloaded, interpreter, events = interpret("#{unverified} #{technician}", question: "¿ZX3 respondió?") do |spans|
      calls += 1
      subject = index(spans, unverified)
      finding = index(spans, technician)
      checks = [ { "span" => subject, "status" => calls == 1 ? "not_done" : "done", "result_span" => subject } ]
      checks << { "span" => finding, "status" => "done", "result_span" => -1 } if calls == 2
      numbered(checks: checks, replies: [ {
        "part_id" => "p1", "state" => "complete",
        "spans" => [ finding ] * (Rag::AnswerContract::MAX_REPLY_SPANS + 1), "missing" => []
      } ])
    end

    assert_equal 2, interpreter.requests.size
    assert_equal %w[first repair], invalid(events).pluck("stage")
    assert_equal [ [ unverified, "not_done", unverified ], [ technician, "done", nil ] ],
      reloaded.checks.map { |check| check.values_at("subject", "status", "result") }
  end

  test "a repaired symptom without a span keeps the diagnosis already accepted" do
    fact = "AX1 quedó cerrado."
    calls = 0
    _reloaded, interpreter, events = interpret(fact, question: "¿AX1 quedó cerrado?") do |spans|
      calls += 1
      span = index(spans, fact)
      numbered(
        move: "answer_pending",
        observations: [ span ] * (calls == 1 ? Rag::TurnPerception::MAX_TURN_OBSERVATIONS + 1 : 1),
        replies: [ { "part_id" => "p1", "state" => "complete", "spans" => [ span ], "missing" => [] } ],
        symptom: {
          "status" => (calls == 1 ? "undetermined" : "persists"),
          "symptom_span" => -1, "test_span" => -1
        },
        search: [ "AX1" ]
      )
    end

    assert_equal 2, interpreter.requests.size
    assert_equal %w[first repair], invalid(events).pluck("stage")
    assert_equal [ { "field" => "observations", "reason" => "too_many_items" } ], invalid(events).first.fetch("reasons")
    assert_equal [ { "field" => "symptom", "reason" => "symptom_span_required" } ], invalid(events).last.fetch("reasons")
    assert_empty events.select { |event| event["kind"] == "interpreter_failure" }
    diagnosis = events.find { |event| event["kind"] == "diagnostic_turn" }
    assert_equal "undetermined", diagnosis.fetch("status")
    assert_equal "AX1", diagnosis.fetch("search")
    assert_nil diagnosis["symptom"]
    assert_nil diagnosis["test"]
  end

  test "review guidance reaches the interpreter only with an active diagnostic check" do
    turn = "¿En qué punto hago esa comprobación?"
    question = "¿Qué lectura dejó la prueba?"
    _, review, = interpret(turn, question: question) { numbered(move: "review_check") }
    _, opening, = interpret(turn) { numbered(move: "follow_up") }
    _, safety, = interpret(turn, question: question, purpose: "safety") { numbered(move: "unclear", clarification_target: "referent") }

    assert_includes review.system_prompt, Rag::TurnInterpreter::CHECK_REVIEW_GUIDANCE
    assert_includes review.move_enum, "review_check"
    [ opening, safety ].each do |client|
      assert_equal Rag::TurnInterpreter::INDEXED_GUIDANCE, client.system_prompt
      assert_not_includes client.move_enum, "review_check"
    end
  end

  test "the contextual prompt describes numbered declarations and uses synthetic designators" do
    prompt = Rag::TurnInterpreter.system_prompt(contextual: true)
    %w[DCL DOS EA P28 0102].each { |designator| assert_not_includes prompt, designator }
    %w[AX1 BX2 ZX3].each { |designator| assert_includes prompt, designator }
    assert_includes prompt, "Use -1 for absent new_work_evidence"
    assert_includes prompt, "such as AX1, is assert"
    assert_includes prompt, "BX2 was checking"
    assert_includes prompt, "work_relation, referent or correction_target"
    assert_includes prompt, "Select at most #{Rag::TurnPerception::MAX_TURN_OBSERVATIONS} observations"
    # Field pilot 2026-12-11: «si» without its accent to a yes/no check was
    # left unbound twice, and the same question was asked again.
    assert_includes prompt, "A bare yes or no to a yes/no part is its complete answer"
    assert_includes prompt, "«si» alone after «¿Se enciende…?» is «sí»"
    prompt = Rag::TurnInterpreter.system_prompt(contextual: true)
    assert_not_equal Rag::TurnInterpreter::PROMPT, prompt
    assert_includes prompt, "Select at most #{Rag::TurnPerception::MAX_TURN_OBSERVATIONS} observations"
  end

  test "an obsolete reply retires the open diagnostic part and the offer becomes a new question" do
    text = "AX1 quedó cerrado."
    question = "¿AX1 quedó abierto o cerrado?"
    episode, client, events = interpret(text, question: question) do |spans|
      numbered(move: "answer_pending", replies: [ {
        "part_id" => "p1", "state" => "obsolete", "spans" => [ index(spans, text) ],
        "missing" => [], "reason" => "El estado posterior deja sin efecto la pregunta."
      } ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_empty field_drops(events)
    assert_equal "obsolete", Rag::AnswerContract.part_state(episode, "p1")
    offer = Rag::NextStep.offer(episode: episode, outcome: nil, diagnosis: nil)
    assert_equal [ "nueva" ], offer.fetch(:actions)
    assert_nil offer[:defer]
  end

  test "an obsolete reply on a safety part is a field drop and the part stays open" do
    text = "AX1 quedó cerrado."
    question = "¿AX1 quedó abierto o cerrado?"
    episode, client, events = interpret(text, question: question, purpose: "safety") do |spans|
      numbered(move: "answer_pending", replies: [ {
        "part_id" => "p1", "state" => "obsolete", "spans" => [ index(spans, text) ],
        "missing" => [], "reason" => "El estado posterior deja sin efecto la pregunta."
      } ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_includes field_drops(events), { "field" => "replies[0]", "reason" => "obsolete_not_diagnostic" }
    assert_nil Rag::AnswerContract.part_state(episode, "p1")
  end

  test "an obsolete reply without a technician fragment is a field drop" do
    question = "¿AX1 quedó abierto o cerrado?"
    episode, client, events = interpret("AX1 quedó cerrado.", question: question) do
      numbered(move: "answer_pending", replies: [ {
        "part_id" => "p1", "state" => "obsolete", "spans" => [], "missing" => [], "reason" => "Sin fragmento."
      } ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_includes field_drops(events), { "field" => "replies[0].spans", "reason" => "obsolete_without_fragment" }
    assert_nil Rag::AnswerContract.part_state(episode, "p1")
  end

  test "a missing note over the cap is trimmed and the answer is kept without a repair" do
    text = "AX1 quedó cerrado."
    episode, client, events = interpret(text, question: "¿AX1 quedó abierto o cerrado?") do |spans|
      numbered(move: "answer_pending", replies: [ {
        "part_id" => "p1", "state" => "complete", "spans" => [ index(spans, text) ], "missing" => [ "n" * 198 ]
      } ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_includes field_drops(events).pluck("reason"), "missing_over_cap"
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p1")
  end

  private

  def interpret(turn, question: nil, observation: nil, purpose: "diagnostic", confirmed_controller: nil, &payload)
    isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "owner") do
      user = users(:one)
      kase = FieldCases::Create.call(account: accounts(:legacy), user: user).field_case
      session = FieldCases::TurnContext.build(kase, focus: [])
      now = Time.current
      episode = Rag::ActiveEpisode.open(correlation_id: "query:seed", now: now)
      episode.append_identifier!("AX1", correlation_id: "query:seed")
      episode.append_observation!(observation, correlation_id: "query:seed") if observation
      if confirmed_controller
        episode.write_fact!("controller", status: "known", value: confirmed_controller, source: "user", correlation_id: "query:seed", at: now.iso8601)
      end
      if question
        episode.pending_question = { "type" => "documented_context", "question" => question, "targets" => [],
          "purpose" => purpose, "asked_cid" => "query:seed" }
        Rag::AnswerContract.stamp!(episode)
      end
      session.update!(active_episode: episode.to_h)
      interpreter = InterpreterDouble.new(&payload)
      events = Rag::ValidationCapture.capture do
        session.record_user_turn!(turn, user_id: user.id, correlation_id: "query:current", interpreter_client: interpreter, now: now)
      end
      reloaded = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(session.active_episode)), now: now)
      [ reloaded, interpreter, events ]
    end
  end

  # A confirmed catalog entry for a drive's fault listing the viewer may read.
  def with_drive_listing(role: "component", &block)
    account = accounts(:legacy)
    key = "bulk_uploads/3/2026-08-24/codigos de falla v3f.pdf"
    uid = SecureRandom.uuid
    KbDocument.create!(account: account, s3_key: key, display_name: "codigos de falla v3f", document_uid: uid, aliases: [])
    entry = {
      "account_id" => account.id.to_s, "document_id" => uid, "s3_key" => key, "display_name" => "codigos de falla v3f",
      "brands" => [ "KONE" ], "designators" => [ "V3F16L" ], "confirmed" => true, "role" => role,
      "evidence_page" => 1, "evidence_text" => "KONE V3F16L Drive FAULT CODES"
    }
    Rag::DocumentIdentityCatalog.with_catalog(Rag::DocumentIdentityCatalog.new({ "documents" => [ entry ] }), &block)
  end

  def numbered(**changes)
    { move: "report", identities: [], observations: [], clarification_target: nil, checks: [], replies: [],
      symptom: { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, search: [] }.merge(changes).stringify_keys
  end

  def identity(span, act)
    { "span" => span, "act" => act, "slot_hint" => "designator" }
  end

  def index(spans, text)
    spans.find { |span| span["text"] == text }.fetch("index")
  end

  def applied(events)
    events.find { |event| event["kind"] == "perception_applied" }
  end

  def invalid(events)
    events.select { |event| event["kind"] == "interpreter_invalid" }
  end

  def field_drops(events)
    events.select { |event| event["kind"] == "interpreter_field_drops" }.flat_map { |event| event.fetch("field_drops") }
  end
end
