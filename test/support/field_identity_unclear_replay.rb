# frozen_string_literal: true

require_relative "field_turn_activity_replay"
require_relative "field_unavailable_replay"

# Point 2: an identity (manufacturer/model/controller) stated inside a turn
# that is otherwise unclear must stay in the episode even though the
# clarification remains open. "documented_pending" is the mid-case condition:
# a documented_context question was already open before this turn.
module FieldIdentityUnclearReplay
  PENDING_QUESTION = "¿Qué mostraba la pantalla del controlador antes de este corte?"
  PENDING_WHY = "La lectura previa a la pérdida de tensión permite distinguir si el corte generó el fallo o solo lo reveló."

  MID_CASE_MIXED = "No sé si sigo en el mismo tablero o ya es el de otra parada. El controlador que tengo ahora es un GECB."

  REFERENT_MIXED = "¿Dónde mido eso? El controlador que tengo delante es un GECB."

  module_function

  def run(directory)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    mid_case = run_mid_case_pending(directory.join("mid-case-pending"))
    referent = run_referent_regression(directory.join("referent-regression"))
    result = {
      "live" => [ mid_case, referent ],
      "passed" => [ mid_case, referent ].all? { |row| row.fetch("passed") }
    }
    FieldIdentityReplay.write_json(directory, "summary", result)
    result
  end

  # The bug: a documented_context pending is open (mid-case) and the turn is
  # unclear (work_relation) but also states a controller identity. The
  # identity must be written and the pending must stay exactly as it was.
  def run_mid_case_pending(folder)
    episode = FieldUnavailableReplay.initial_episode(question: PENDING_QUESTION, why: PENDING_WHY)
    pending_before = episode.pending_question.dup
    session = FieldCases::TurnContext.new(conversation_history: [
      { "role" => "assistant", "content" => PENDING_QUESTION, "correlation_id" => episode.pending_question.fetch("asked_cid") }
    ])
    row = FieldTurnActivityReplay.live_turn(folder, episode, session, MID_CASE_MIXED)
    row.merge(
      "controller" => episode.fact("controller")&.dig("value"),
      "pending_unchanged" => episode.pending_question == pending_before,
      "passed" => row["move"] == "unclear" && episode.fact("controller")&.dig("value") == "GECB" &&
        episode.pending_question == pending_before
    )
  end

  # Regression guard: the already-working path (unclear + clarification_target
  # referent, two open parts of the same documented_context question) must
  # keep writing the identity exactly as before.
  def run_referent_regression(folder)
    cid = FieldCases::Payload.correlation_for("text")
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current)
    episode.pending_question = {
      "type" => "documented_context", "question" => "¿Qué tensión registraste en la entrada de señal?",
      "purpose" => "diagnostic", "targets" => [], "asked_cid" => cid,
      "shown" => { "question" => "¿Qué tensión registraste en la alimentación?", "targets" => [] }
    }
    Rag::AnswerContract.stamp!(episode)
    session = FieldCases::TurnContext.new(conversation_history: [
      { "role" => "assistant",
        "content" => "¿Qué tensión registraste en la entrada de señal, o en la alimentación?", "correlation_id" => cid }
    ])
    row = FieldTurnActivityReplay.live_turn(folder, episode, session, REFERENT_MIXED)
    row.merge(
      "controller" => episode.fact("controller")&.dig("value"),
      "passed" => row["move"] == "unclear" && episode.fact("controller")&.dig("value") == "GECB" && episode.pending_question.present?
    )
  end
end
