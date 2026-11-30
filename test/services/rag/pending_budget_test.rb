# frozen_string_literal: true

require "test_helper"

# Saving the question a turn published, near the 4 KB episode budget. The
# question may be stored, or refused with the previous state restored, but it
# never costs the case an observation, a check or a declared datum. Only
# unindexed excerpts, which the history can rebuild, are dropped to make room.
class Rag::PendingBudgetTest < ActiveSupport::TestCase
  NOW = Time.zone.parse("2026-11-20 10:00:00 -03:00")
  CID = "query:budget"
  OBSERVATIONS = [
    "En el.piso 3 la puerta intenta cerrar y vuelve abrir " + "a" * 100,
    "En el historial de eventos aparece 0102 0pMode DTC " + "b" * 100,
    "Encontré residuos en la guía del piso 3 " + "c" * 100
  ].freeze
  CHECKS = [
    { "subject" => "Todavía no he confirmado el estado de DCL", "status" => "not_done" },
    { "subject" => "No llegamos a verificar DFC", "status" => "not_done" },
    { "subject" => "Encontré residuos en la guía y los retiré", "status" => "done", "result" => "puerta cerró" }
  ].freeze

  test "a documented question near the limit keeps every observation and check, in both flag modes" do
    [ nil, "true" ].each do |flag|
      with_check_outcome_flag(flag) do
        outcomes = lengths.map { |length| outcome(question("documented_context", length)) }

        assert_includes outcomes.map(&:first), nil, "short questions are stored (flag #{flag.inspect})"
        assert_includes outcomes.map(&:first), "pending_overflow", "the sweep reaches the budget (flag #{flag.inspect})"
        outcomes.each { |_code, kept, stored| assert_case_kept(kept, stored) }
      end
    end
  end

  test "dropping excerpts is what makes room, and the question is then stored" do
    with_check_outcome_flag("true") do
      episode = build_episode(excerpts: 8)
      before = episode.observations.deep_dup
      question = question("documented_context", 380)

      assert Rag::ActiveEpisode.budget_refused?(episode.serial_hash.merge("pending_question" => question).compact),
        "with its excerpts the payload does not fit"
      assert_nil Rag::ActiveEpisodeTurn.install_pending!(episode, question, CID)

      stored = episode.to_h
      assert_equal question["question"], stored.dig("pending_question", "question")
      assert_equal before, stored["observations"]
      assert_operator stored["excerpts"].to_a.size, :<, 8, "the oldest excerpts went first"
      assert_equal episode.excerpts.last(stored["excerpts"].to_a.size), stored["excerpts"].to_a, "and the newest stayed"
      assert_equal CHECKS.pluck("subject"), stored["checks"].pluck("subject")
    end
  end

  test "with the flag on the controller label question is stored as the documented one is; flag off it is refused" do
    question = question("controller", 380)

    with_check_outcome_flag("true") do
      episode = build_episode(excerpts: 8)
      assert_nil Rag::ActiveEpisodeTurn.install_pending!(episode, question, CID)
      assert_case_kept(episode, episode.to_h)
      assert_equal "controller", episode.to_h.dig("pending_question", "type")
    end
    with_check_outcome_flag("false") do
      episode = build_episode(excerpts: 8)
      assert_equal "pending_overflow", Rag::ActiveEpisodeTurn.install_pending!(episode, question, CID)
      assert_case_kept(episode, episode.to_h)
      assert_nil episode.to_h["pending_question"]
    end
  end

  # Otis T6, live 20261127T152201Z: the episode was serialized with the
  # published question still stored, a few bytes over the budget, and the two
  # oldest checks (DCL declared not done) went. The question is cleared later
  # in the turn, so the room was there when they were already lost.
  test "over the budget a check with a result goes before a declared not-done one, with the flag on" do
    with_check_outcome_flag("true") do
      episode = overflowing_episode(by: 40)
      stored = episode.to_h

      assert_operator JSON.generate(stored).bytesize, :<=, Rag::ActiveEpisode.max_bytes
      assert_equal [ "Todavía no he confirmado el estado de DCL", "No llegamos a verificar DFC" ], stored["checks"].pluck("subject")
      assert_equal %w[not_done not_done], stored["checks"].pluck("status")
      assert_equal 4, stored["observations"].size, "observations are not what makes room"

      # Needing more room, the done check still goes first. A not-done one is
      # dropped, oldest first, only when no done check is left.
      stored = overflowing_episode(by: 190).to_h
      assert_operator JSON.generate(stored).bytesize, :<=, Rag::ActiveEpisode.max_bytes
      assert_equal [ "not_done" ], stored["checks"].pluck("status").uniq
      assert_equal [ "No llegamos a verificar DFC" ], stored["checks"].pluck("subject")
    end
  end

  test "with the flag off the previous budget drops the oldest check first" do
    with_check_outcome_flag("false") do
      episode = overflowing_episode(by: 40)
      stored = episode.to_h

      assert_operator JSON.generate(stored).bytesize, :<=, Rag::ActiveEpisode.max_bytes
      assert_not_includes stored.fetch("checks", []).pluck("subject"), "Todavía no he confirmado el estado de DCL"
    end
  end

  test "a payload that fits keeps every check in both modes" do
    [ "true", "false" ].each do |flag|
      with_check_outcome_flag(flag) do
        episode = overflowing_episode(by: -300)
        assert_equal CHECKS.pluck("subject"), episode.to_h["checks"].pluck("subject")
      end
    end
  end

  private

  # Three checks (two not done, the newest done) and four observations, with
  # a stored question whose length leaves the payload `by` bytes over the
  # budget of the current mode (negative: under it).
  def overflowing_episode(by:)
    episode = build_episode(excerpts: 0)
    episode.observations = []
    OBSERVATIONS.each { |text| episode.append_observation!(text, correlation_id: CID) }
    episode.append_observation!("el LED DFC se encendió " + "d" * 100, correlation_id: CID)
    episode.pending_question = { "type" => "documented_context", "question" => "¿" + "q" * 20 + "?", "targets" => [] }
    gap = Rag::ActiveEpisode.max_bytes - JSON.generate(episode.serial_hash.compact).bytesize
    episode.pending_question["question"] = "¿" + "q" * [ 20 + gap + by, 1 ].max + "?"
    episode
  end

  def lengths
    (0..60).map { |step| 100 + step * 25 }
  end

  def question(type, length)
    text = "¿La puerta del piso 3 es frontal o trasera? #{'x' * length}".first(length)
    { "type" => type, "question" => text, "targets" => [] }
  end

  def outcome(question)
    episode = build_episode(excerpts: 8)
    code = Rag::ActiveEpisodeTurn.install_pending!(episode, question, CID)
    [ code, episode, episode.to_h ]
  end

  def assert_case_kept(episode, stored)
    assert_equal OBSERVATIONS, stored["observations"].pluck("text")
    assert_equal CHECKS.pluck("subject"), stored["checks"].pluck("subject")
    assert_equal CHECKS.pluck("status"), stored["checks"].pluck("status")
    assert_equal OBSERVATIONS, episode.observations.pluck("text")
    assert_operator JSON.generate(stored).bytesize, :<=, Rag::ActiveEpisode.max_bytes
  end

  def build_episode(excerpts:)
    episode = Rag::ActiveEpisode.open(correlation_id: CID, now: NOW)
    episode.goal = { "text" => "En el.piso 3 la puerta intenta cerrar y vuelve abrir", "correlation_id" => CID }
    episode.observations = OBSERVATIONS.map { |text| { "text" => text, "correlation_id" => CID } }
    episode.checks = CHECKS.map { |row| row.merge("correlation_id" => CID) }
    episode.excerpts = Array.new(excerpts) do |index|
      { "text" => "Frase sin indexar número #{index} #{'z' * 300}", "cid" => CID, "a" => 0, "b" => 10, "source" => "turn_excerpt" }
    end
    episode
  end
end
