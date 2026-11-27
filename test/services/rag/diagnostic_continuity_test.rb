# frozen_string_literal: true

require "test_helper"

# Thyssen n2 T5 and Otis n1 T2 of the 27-nov-2026 diagnostic episodes
# (tmp/field_companion/diagnostic_episodes/20261127T002105Z and 20261127T002925Z).
#
# The captured interpreter outputs reproduce each failure and show which layer
# owns it. Doubles prove the corrected contract. No model is called: the real
# generation is a separate, authorized validation.
#
# The assertions read the stored ledger and the saved question. The published
# line must be the saved pending. Nothing here depends on how the answer is
# laid out, and no fidelity guard is relaxed.
class Rag::DiagnosticContinuityTest < ActiveSupport::TestCase
  FIXTURE = Rails.root.join("test/fixtures/files/field_companion/diagnostic_continuity_20261127.json")
  READING = "Con la puerta cerrada y trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-"
  INTERVENTION = "Alineé el trinco"
  EA_PERSISTS = "Alineé el trinco y ahora la puerta cierra y engancha, pero el display sigue marcando EA."
  DECLINE = "No lo tengo."
  MANUAL = { "number" => 1, "document_key" => "manuales/equipo.pdf", "page" => "12", "content" => "Indicador de estado" }.freeze

  class InterpreterDouble
    attr_reader :requests

    def initialize(&payload)
      @payload = payload
      @requests = []
    end

    def converse(params)
      request = JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      @requests << request
      input = @payload.call(request.dig("work_context", "spans"))
      block = { "tool_use" => { "name" => "turn_perception", "input" => input } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
  end

  # --- Thyssen n2, T5 -------------------------------------------------------

  test "thyssen T5 as captured: the interpreter's partial is stored as declared and the reading is kept" do
    turn = captured("thyssen_n2", "t5")
    result = replay(turn) { turn.fetch("interpreter_raw") }
    episode = result[:episode]

    assert_empty invalid(result)
    # First divergence: the interpreter cited the reading and still declared it missing.
    assert_equal "partial", Rag::AnswerContract.part_state(episode, "p2")
    assert_equal [ "p2" ], Rag::AnswerContract.required_checks(episode).pluck("part_id")
    assert_equal turn.dig("interpreter_raw", "replies", 0, "missing").first, result[:events].find { |event| event["kind"] == "check_outcome" }.dig("missing", "r3")
    # Ruby owns the reading: it survives with this turn's correlation id and the earlier one stays.
    assert_equal [ "query:72aee22f-f2c8-42a0-9728-f170b9c8c14b", turn.fetch("correlation_id") ], readings(episode).pluck("correlation_id")
  end

  test "thyssen T5 corrected: the reading completes the check and the case moves on" do
    turn = captured("thyssen_n2", "t5")
    result = replay(turn) { |spans| thyssen_complete(spans) }
    episode = result[:episode]
    cid = turn.fetch("correlation_id")

    assert_empty invalid(result)
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p2")
    assert_empty Rag::AnswerContract.required_checks(episode)
    assert_equal "persists", result[:session].diagnostic_turn_for(cid).status

    reloaded = reload(episode)
    # Reading, its condition and the persistence of the fault are all in the reloaded state.
    this_turn = reloaded.observations.select { |row| row["correlation_id"] == cid }.pluck("text")
    assert_includes this_turn, READING
    assert_includes this_turn.join(" "), "trabada"
    assert reloaded.observations.any? { |row| row["text"].include?("sigue marcando EA") }
    assert_equal READING, reloaded.checks.find { |row| row["correlation_id"] == cid }&.fetch("result")
    # The reading before the intervention keeps its own row.
    before = readings(reloaded).first
    assert_equal "query:72aee22f-f2c8-42a0-9728-f170b9c8c14b", before["correlation_id"]
    assert_equal 2, readings(reloaded).size
  end

  test "thyssen T5 corrected: the old reading is not asked again and a backed new question replaces it" do
    turn = captured("thyssen_n2", "t5")
    result = replay(turn) { |spans| thyssen_complete(spans) }
    episode = result[:episode]

    offer = flagged { Rag::NextStep.offer(episode: episode, outcome: nil, diagnosis: nil) }
    assert_equal [ "nueva" ], offer.fetch(:actions)
    assert_nil offer[:defer]

    repeat = decide(result, turn, '<seguimiento accion="repetir" origen="terreno"></seguimiento>')
    assert_equal "no_open_check", repeat.reason
    assert_not repeat.repeat?

    asked = '<seguimiento accion="nueva" origen="manual" fuente="1" motivo_pregunta="Distingue el estado pendiente.">¿Qué mostró el indicador de estado?</seguimiento>'
    decision = decide(result, turn, asked)
    assert_nil decision.reason
    assert_equal :new, decision.action
    assert_published_equals_saved(episode, decision)
    assert_not_includes reload(episode).pending_question["question"], "RA-53/P28"
  end

  test "thyssen T5: a fidelity guard still discards an unsourced manual question after the answer is complete" do
    turn = captured("thyssen_n2", "t5")
    result = replay(turn) { |spans| thyssen_complete(spans) }
    unsourced = captured("thyssen_n2", "t6").fetch("generator_followup")

    decision = decide(result, turn, unsourced)

    assert_equal :none, decision.action
    assert_nil decision.line
    assert_nil flagged { Rag::ActiveEpisodeTurn.apply_next_step!(result[:episode], decision, turn.fetch("correlation_id")) }
    assert_nil reload(result[:episode]).pending_question
  end

  test "a partial answer keeps the check required and a reading cited by it is stored" do
    turn = captured("thyssen_n2", "t5")
    result = replay(turn) do |spans|
      thyssen_complete(spans).merge("replies" => [ { "part_id" => "p2", "state" => "partial", "spans" => [ index(spans, READING) ],
        "missing" => [ "Si el display sigue marcando el código" ] } ])
    end

    assert_equal "partial", Rag::AnswerContract.part_state(result[:episode], "p2")
    assert_equal [ "p2" ], Rag::AnswerContract.required_checks(result[:episode]).pluck("part_id")
    assert_equal 2, readings(reload(result[:episode])).size
  end

  test "a selected fragment that is not cited as an answer stays one row" do
    turn = captured("thyssen_n2", "t5").merge("message" => "Estoy en la puerta 3. Sigo en el piso 3.")
    result = replay(turn) do |spans|
      numbered(move: "report", observations: [ index(spans, "Estoy en la puerta 3.") ])
    end
    again = replay(turn.merge("episode_before" => result[:episode].to_h, "correlation_id" => "query:next")) do |spans|
      numbered(move: "report", observations: [ index(spans, "Estoy en la puerta 3.") ])
    end

    assert_equal 1, again[:episode].observations.count { |row| row["text"] == "Estoy en la puerta 3." }
  end

  test "restating a reading keeps two rows at most: the first one and the latest turn" do
    episode = flagged { Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current) }
    text = "Medí 0 Vcc en AX1"
    episode.append_observation!(text, correlation_id: "query:a", restate: true)
    episode.append_observation!(text, correlation_id: "query:a", restate: true)
    assert_equal [ "query:a" ], episode.observations.pluck("correlation_id")

    episode.append_observation!(text, correlation_id: "query:b", restate: true)
    episode.append_observation!(text, correlation_id: "query:b", restate: true)
    assert_equal [ "query:a", "query:b" ], episode.observations.pluck("correlation_id")

    # A third intervention gives the same value again. It is this turn's
    # reading: the second row moves to it and the first one stays.
    episode.append_observation!(text, correlation_id: "query:c", restate: true)
    assert_equal [ "query:a", "query:c" ], episode.observations.pluck("correlation_id")
    assert_equal [ text ], Rag::NextStep.indexed_evidence(episode, "query:c")

    covered = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    covered.append_observation!(text, correlation_id: "query:a")
    covered.append_observation!("#{text} sigue igual", correlation_id: "query:b", restate: true)
    assert_equal [ "query:a" ], covered.observations.pluck("correlation_id")

    plain = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    plain.append_observation!(text, correlation_id: "query:a")
    plain.append_observation!(text, correlation_id: "query:b")
    plain.append_observation!("La puerta sigue abierta", correlation_id: "query:a", restate: true)
    plain.append_observation!("La puerta sigue abierta", correlation_id: "query:b", restate: true)
    assert_equal [ "query:a", "query:a" ], plain.observations.pluck("correlation_id")
  end

  # --- Otis n1, T2 and T3 ---------------------------------------------------

  test "otis T2 as captured: the decline is unanswered and NextStep repeats the photocell question" do
    turn = captured("otis_n1", "t2")
    result = replay(turn) { turn.fetch("interpreter_raw") }
    episode = result[:episode]

    # First divergence: "No lo tengo" was not recorded as unknown.
    assert_equal({}, episode.replies.group_by { |reply| reply["p"] }.select { |_, rows| rows.any? })
    assert_equal [ "p1" ], Rag::AnswerContract.required_checks(episode).pluck("part_id")

    decision = decide(result, turn, turn.fetch("generator_followup"))
    assert_equal "unsupported_deferral", decision.reason
    assert decision.repeat?
    assert_equal turn.dig("episode_before", "pending_question", "question"), decision.line
  end

  test "otis T2 corrected: a decline is unknown with the literal fragment and the check is not asked again" do
    turn = captured("otis_n1", "t2")
    result = replay(turn) { |spans| decline(spans, "unknown") }
    episode = result[:episode]
    message = turn.fetch("message")

    assert_empty invalid(result)
    reply = episode.replies.sole
    assert_equal %w[p1 unknown diagnostic], reply.values_at("p", "state", "purpose")
    assert_equal DECLINE, message[reply["a"]...reply["b"]]
    assert_equal turn.dig("episode_before", "pending_question", "asked_cid"), reply["asked_cid"]
    assert_empty Rag::AnswerContract.required_checks(episode)
    unverified = flagged { Rag::CheckOutcome.current(episode: episode, session: result[:session], correlation_id: turn.fetch("correlation_id")) }.unverified
    assert_equal 1, unverified.size
  end

  test "otis T2 corrected: the next question comes from the photo, the cause stays open and the saved line is the published one" do
    turn = captured("otis_n1", "t2")
    result = replay(turn) { |spans| decline(spans, "unknown") }
    episode = result[:episode]

    offer = flagged { Rag::NextStep.offer(episode: episode, outcome: nil, diagnosis: nil) }
    assert_equal [ "nueva" ], offer.fetch(:actions)
    assert_nil offer[:defer]

    historic = turn.fetch("generator_followup")
    proposed = historic.sub(/ aplaza="[^"]*"/, "").sub(/ motivo="[^"]*"/, "")
    decision = decide(result, turn, proposed)

    assert_nil decision.reason, decision.reason
    assert_equal :new, decision.action
    assert_not decision.closes?
    assert_includes decision.line, "residuos"
    assert_published_equals_saved(episode, decision)
    assert_not_includes reload(episode).pending_question["question"], "LRD"
    assert_equal "unknown", Rag::AnswerContract.part_state(reload(episode), "p1")
  end

  test "otis T2 corrected: a deferral that names the settled part is not accepted" do
    turn = captured("otis_n1", "t2")
    result = replay(turn) { |spans| decline(spans, "unknown") }

    decision = decide(result, turn, turn.fetch("generator_followup"))

    assert_equal "no_open_check", decision.reason
    assert_not_equal :new, decision.action
  end

  test "otis T2 corrected: a declined check with no usable proposal closes without a question and the case stays open" do
    turn = captured("otis_n1", "t2")
    result = replay(turn) { |spans| decline(spans, "unknown") }
    episode = result[:episode]

    [ "", turn.fetch("generator_followup").sub(/ aplaza="[^"]*"/, "").sub(/ motivo="[^"]*"/, "").sub(/>[^<]*</, "><") ].each do |markup|
      decision = decide(result, turn, markup)

      assert decision.closes?, "#{markup.inspect} gave #{decision.action}"
      assert_nil decision.line
      assert_nil decision.pending
    end

    decision = decide(result, turn, "")
    assert_nil flagged { Rag::ActiveEpisodeTurn.apply_next_step!(episode, decision, turn.fetch("correlation_id")) }
    reloaded = reload(episode)
    assert_nil reloaded.pending_question
    # The decline is kept as unverified; nothing declares the cause found.
    assert_equal "unknown", Rag::AnswerContract.part_state(reloaded, "p1")
    assert_equal 1, flagged { Rag::CheckOutcome.current(episode: reloaded, session: result[:session]) }.unverified.size
  end

  # Otis n1 T6 and Otis n3 T6 of 27-nov-2026: a valid unknown on the open check
  # came with move unclear and a referent target. The route read only the move,
  # clarified and published the pending again.
  test "an unclear referent that also holds an accepted reply is a reply to the pending check" do
    turn = captured("otis_n1", "t2")
    result = replay(turn) do |spans|
      decline(spans, "unknown").merge("move" => "unclear", "clarification_target" => "referent")
    end

    applied = result[:events].find { |event| event["kind"] == "perception_applied" }
    assert_equal "answer_pending", applied["move"]
    assert_nil applied["clarification_target"]
    drops = result[:events].select { |event| event["kind"] == "interpreter_field_drops" }.flat_map { |event| event["field_drops"] }
    assert_includes drops.pluck("reason"), "unclear_with_accepted_reply"
    assert_equal "unknown", Rag::AnswerContract.part_state(result[:episode], "p1")
    assert_empty Rag::AnswerContract.required_checks(result[:episode])
  end

  test "an unclear referent without an accepted reply stays a clarification" do
    turn = captured("otis_n1", "t2").merge("message" => "No sé cuál. Estoy en el piso 3.")
    result = replay(turn) do |spans|
      numbered(move: "unclear", clarification_target: "referent",
        replies: [ { "part_id" => "p1", "state" => "unanswered", "spans" => [], "missing" => [ "Qué observó" ] } ])
    end

    applied = result[:events].find { |event| event["kind"] == "perception_applied" }
    assert_equal "unclear", applied["move"]
    assert_equal "referent", applied["clarification_target"]
  end

  test "only a referent is dropped: an unclear work_relation keeps its clarification" do
    turn = captured("otis_n1", "t2")
    result = replay(turn) do |spans|
      decline(spans, "unknown").merge("move" => "unclear", "clarification_target" => "work_relation")
    end

    applied = result[:events].find { |event| event["kind"] == "perception_applied" }
    assert_equal "unclear", applied["move"]
    assert_equal "work_relation", applied["clarification_target"]
  end

  test "otis T3 corrected: a second decline is also unknown" do
    turn = captured("otis_n1", "t3")
    result = replay(turn) do |spans|
      decline(spans, "unknown", text: "No lo tengo, la verdad.")
    end

    assert_equal "unknown", Rag::AnswerContract.part_state(result[:episode], "p1")
    assert_empty Rag::AnswerContract.required_checks(result[:episode])
  end

  test "an unverified safety check stays required after the decline and is repeated" do
    turn = captured("otis_n1", "t2")
    safety = turn.merge("episode_before" => turn.fetch("episode_before").deep_merge("pending_question" => { "purpose" => "safety" }))
    result = replay(safety) { |spans| decline(spans, "unknown") }
    episode = result[:episode]

    assert_equal "unknown", Rag::AnswerContract.part_state(episode, "p1")
    assert_equal [ [ "p1", "safety" ] ], Rag::AnswerContract.required_checks(episode).map { |row| row.values_at("part_id", "purpose") }

    proposed = turn.fetch("generator_followup").sub(/ aplaza="[^"]*"/, "").sub(/ motivo="[^"]*"/, "")
    decision = decide(result, safety, proposed)

    assert decision.repeat?
    assert_equal turn.dig("episode_before", "pending_question", "question"), decision.line
    assert_published_equals_saved(episode, decision)
  end

  # Thyssen n3 T7 of 20261127T013948Z: the episode was 21 bytes under its cap.
  # The unknown was refused for budget, p4 stayed required and was asked again
  # in T7 and T8.
  test "thyssen n3 T7: a decline near the episode budget is stored and the check is not asked again" do
    turn = captured("thyssen_n3", "t7")
    result = replay(turn) { turn.fetch("interpreter_raw") }
    episode = result[:episode]

    refused = result[:events].select { |event| event["kind"] == "answer_report" }.flat_map { |event| Array(event["refused"]) }
    assert_empty refused
    assert_equal "unknown", Rag::AnswerContract.part_state(episode, "p4")
    assert_empty Rag::AnswerContract.required_checks(episode)
    assert JSON.generate(episode.to_h).bytesize <= Rag::ActiveEpisode.max_bytes
    assert_equal reload(episode).observations.pluck("text"), episode.observations.pluck("text")

    offer = flagged { Rag::NextStep.offer(episode: episode, outcome: nil, diagnosis: nil) }
    assert_equal [ "nueva" ], offer.fetch(:actions)
  end

  test "a message that says nothing about the part leaves it unanswered and open" do
    turn = captured("otis_n1", "t2").merge("message" => "Estoy en el piso 3 con la consola abierta.")
    result = replay(turn) do |spans|
      numbered(move: "report", observations: [ index(spans, "Estoy en el piso 3 con la consola abierta.") ],
        replies: [ { "part_id" => "p1", "state" => "unanswered", "spans" => [], "missing" => [ "Qué observó en la célula" ] } ])
    end

    assert_empty result[:episode].replies
    assert_equal [ "p1" ], Rag::AnswerContract.required_checks(result[:episode]).pluck("part_id")
    assert_equal turn.dig("episode_before", "pending_question", "question"), result[:episode].pending_question["question"]
  end

  # --- Interpreter contract -------------------------------------------------

  test "the numbered guidance defines the four outcomes with synthetic designators" do
    flagged do
      prompt = Rag::TurnInterpreter.system_prompt(contextual: true)
      assert_includes prompt, "Unknown is the technician saying they do not have, cannot obtain or cannot verify what the part asks"
      assert_includes prompt, "Unanswered is only for a message that says nothing about the part"
      assert_includes prompt, "Before choosing partial, read every fragment of this message"
      assert_includes prompt, "a reading stated after or together with an intervention"
      %w[DCL DOS DFC EA P28 LRD 0102].each { |designator| assert_not_includes prompt, designator }
    end
  end

  test "an unknown that cites a fragment about another designator is not stored for the open check" do
    turn = captured("otis_n1", "t2").merge("message" => "No tengo el estado de BX2. Aquí va la foto.")
    result = replay(turn) do |spans|
      decline(spans, "unknown", text: "No tengo el estado de BX2.")
    end

    assert_empty result[:episode].replies
    assert_equal [ "p1" ], Rag::AnswerContract.required_checks(result[:episode]).pluck("part_id")
  end

  private

  def captured(group, name)
    @captured ||= JSON.parse(FIXTURE.read)
    @captured.fetch(group).fetch(name)
  end

  def flagged(&block)
    with_check_outcome_flag("true", &block)
  end

  # One captured turn: the state before it, the technician's words and an
  # interpreter that answers with `payload`.
  def replay(turn, &payload)
    before = turn.fetch("episode_before")
    now = Time.iso8601(before.fetch("updated_at")) + 20
    result = nil
    travel_to(now) do
      flagged do
        isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "owner") do
          user = users(:one)
          kase = FieldCases::Create.call(account: accounts(:legacy), user: user).field_case
          session = FieldCases::TurnContext.build(kase, focus: [])
          session.update!(active_episode: before)
          interpreter = InterpreterDouble.new do |spans|
            payload.arity.zero? ? payload.call : payload.call(spans)
          end
          events = Rag::ValidationCapture.capture do
            session.record_user_turn!(turn.fetch("message"), user_id: user.id, correlation_id: turn.fetch("correlation_id"),
              interpreter_client: interpreter, now: now)
          end
          episode = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(session.active_episode)), now: now)
          result = { episode: episode, session: session, events: events, interpreter: interpreter, now: now }
        end
      end
    end
    result
  end

  def thyssen_complete(spans)
    reading = index(spans, READING)
    numbered(
      move: "answer_pending",
      observations: [ index(spans, EA_PERSISTS), reading, index(spans, INTERVENTION) ],
      checks: [ { "span" => index(spans, INTERVENTION), "status" => "done", "result_span" => reading } ],
      replies: [ { "part_id" => "p2", "state" => "complete", "spans" => [ reading, index(spans, EA_PERSISTS) ], "missing" => [] } ],
      symptom: { "status" => "persists", "symptom_span" => index(spans, EA_PERSISTS), "test_span" => -1 }
    )
  end

  def decline(spans, state, text: DECLINE)
    numbered(move: "answer_pending",
      replies: [ { "part_id" => "p1", "state" => state, "spans" => [ index(spans, text) ], "missing" => [ "Qué observó en la célula" ] } ])
  end

  def numbered(**changes)
    { move: "report", identities: [], observations: [], clarification_target: nil, checks: [], replies: [],
      new_work_evidence: -1, symptom: { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, search: [] }
      .merge(changes).stringify_keys
  end

  def index(spans, text)
    spans.find { |span| span["text"] == text && span["source"] == "technician" }&.fetch("index") || raise("span not found: #{text}")
  end

  def invalid(result)
    result[:events].select { |event| event["kind"] == "interpreter_invalid" }
  end

  # The captures are dated. The episode's own clock keeps the reload inside
  # its window on any day the suite runs.
  def reload(episode)
    Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(episode.to_h)), now: Time.iso8601(episode.updated_at))
  end

  def readings(episode)
    episode.observations.select { |row| row["text"].start_with?("Con la puerta cerrada y trabada medí 0 Vcc") }
  end

  def decide(result, turn, markup, sources: [ MANUAL ])
    field = Rag::FollowupQuestion.extract(markup)
    flagged do
      outcome = Rag::CheckOutcome.current(episode: result[:episode], session: result[:session], correlation_id: turn.fetch("correlation_id"))
      Rag::NextStep.new(
        episode: result[:episode], outcome: outcome, diagnosis: result[:session].diagnostic_turn_for(turn.fetch("correlation_id")),
        sources: sources, technician_texts: [ turn.fetch("message") ], photo_context: nil,
        correlation_id: turn.fetch("correlation_id"), locale: :es
      ).call(field)
    end
  end

  # I1: the line a technician reads is the pending saved after the reload.
  def assert_published_equals_saved(episode, decision)
    assert_nil flagged { Rag::ActiveEpisodeTurn.apply_next_step!(episode, decision, "query:publish") }
    published = decision.publish("Texto previo.", locale: :es).split("\n\n").last
    saved = reload(episode).pending_question
    assert_equal saved["question"], published.sub(/ \[\d+\]\z/, "")
  end
end
