# frozen_string_literal: true

require "test_helper"

class Rag::ReferenceWarningTest < ActiveSupport::TestCase
  setup do
    Thread.current[:reference_warnings] = nil
  end

  teardown do
    Thread.current[:reference_warnings] = nil
  end

  test "a matching document is never warned and another document is warned once" do
    episode = named_episode
    own = chunk("manuals/zx9.pdf")
    foreign = chunk("manuals/other.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      row("doc-own", "manuals/zx9.pdf", "Nadir", [ "ZX9" ]),
      row("doc-other", "manuals/other.pdf", "Pylon", [ "QQ1" ])
    ] })
    sentence = I18n.t("rag.controller_reference_boundary", locale: :es)

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert_nil Rag::ReferenceWarning.notice(episode: episode, chunks: [ own ], locale: :es)
      assert_empty episode.reference_warnings
      assert_equal sentence, Rag::ReferenceWarning.notice(episode: episode, chunks: [ foreign ], locale: :es)
      assert_nil Rag::ReferenceWarning.notice(episode: episode, chunks: [ foreign ], locale: :es)
    end
  end

  test "the episode remembers the warned document" do
    now = Time.current
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: now)
    state = episode.to_h
    foreign = chunk("manuals/other.pdf")
    sentence = I18n.t("rag.controller_reference_boundary", locale: :es)

    assert_equal sentence, Rag::ReferenceWarning.notice(episode: state, chunks: [ foreign ], locale: :es)
    saved = Rag::ActiveEpisodeTurn.apply_assistant(
      state: state, text: "sigue", now: now, correlation_id: "turn:2"
    )
    assert_nil Rag::ReferenceWarning.notice(episode: saved.state, chunks: [ foreign ], locale: :es)
  end

  # The pilot's BL6 code list has no brand, and the technician named only
  # the controller (2026-12-10).
  test "a document naming the reported designator matches without a manufacturer" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.identifiers = [ { "value" => "BL6" } ]
    own = chunk("manuals/bl6.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [ row("doc-bl6", "manuals/bl6.pdf", nil, [ "BL6" ]) ] })

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert_nil Rag::ReferenceWarning.notice(episode: episode, chunks: [ own ], locale: :es)
      assert_equal [ "Codes" ], Rag::ReferenceWarning.own_document_names(episode, [ own ])
    end
  end

  test "a reported manufacturer matches the document brand by alias and a different one keeps the notice" do
    sentence = I18n.t("rag.controller_reference_boundary", locale: :es)
    doc = chunk("manuals/mcp7.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [ row("doc-mcp7", "manuals/mcp7.pdf", "Thyssen", [ "MCP7" ]) ] })

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert_nil Rag::ReferenceWarning.notice(episode: designated("TKE", "MCP7"), chunks: [ doc ], locale: :es)
      Thread.current[:reference_warnings] = nil
      assert_equal sentence, Rag::ReferenceWarning.notice(episode: designated("Schindler", "MCP7"), chunks: [ doc ], locale: :es)
    end
  end

  test "the reference context tells the generator which documents are the reported equipment's own" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.identifiers = [ { "value" => "BL6" } ]
    own = chunk("manuals/bl6.pdf")
    foreign = chunk("manuals/other.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      row("doc-bl6", "manuals/bl6.pdf", nil, [ "BL6" ]), row("doc-other", "manuals/other.pdf", "Pylon", [ "QQ1" ])
    ] })
    context = lambda do |chunks|
      BedrockRagService.allocate.send(:reference_context_text, nil, episode, documented_question: nil,
        raw_question: "Estoy viendo un BL6. El Er2", correlation_id: "turn:1", chunks: chunks)
    end

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert_includes context.call([ own, foreign ]), "La documentación «Codes» corresponde al equipo que informó el técnico."
      assert_not_includes context.call([ foreign ]), "corresponde al equipo que informó el técnico"
    end
  end

  # NICE3000New read as a model, not a controller (live replay 2026-12-11):
  # the reference route still treats its own manual as confirmed, so the
  # unconfirmed-reference filter keeps the guidance and the follow-up.
  test "the reference route confirms a turn whose documents are all the reported equipment's own" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.write_fact!("model", status: "known", value: "BL6", source: "user", correlation_id: "turn:1", at: Time.current.iso8601)
    own = chunk("manuals/bl6.pdf")
    foreign = chunk("manuals/other.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      row("doc-bl6", "manuals/bl6.pdf", nil, [ "BL6" ]), row("doc-other", "manuals/other.pdf", "Pylon", [ "QQ1" ])
    ] })
    service = BedrockRagService.allocate

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert service.send(:reference_own_equipment?, episode, [ own ])
      assert_not service.send(:reference_own_equipment?, episode, [ own, foreign ])
      assert_not service.send(:reference_own_equipment?, episode, [])
    end
  end

  test "the notice is published at most once per turn even past the remembered documents" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    foreign = (1..6).map { |index| chunk("manuals/other-#{index}.pdf") }
    sentence = I18n.t("rag.controller_reference_boundary", locale: :es)

    assert_equal sentence, Rag::ReferenceWarning.notice(episode: episode, chunks: foreign, locale: :es)
    assert_nil Rag::ReferenceWarning.notice(episode: episode, chunks: foreign, locale: :es)
  end

  private

  def designated(manufacturer, designator)
    now = Time.current
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: now)
    episode.write_fact!("manufacturer", status: "known", value: manufacturer, source: "user", correlation_id: "turn:1", at: now.iso8601)
    episode.identifiers = [ { "value" => designator } ]
    episode
  end

  def named_episode
    now = Time.current
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: now)
    episode.write_fact!(
      "manufacturer", status: "known", value: "Nadir", source: "user",
      correlation_id: "turn:1", at: now.iso8601
    )
    episode.identifiers = [ { "value" => "ZX9" } ]
    episode
  end

  def chunk(key)
    uri = "s3://bucket/#{key}"
    { content: "texto", location_uri: uri, metadata: { "original_source_uri" => uri } }
  end

  def row(document_id, key, brand, designators)
    {
      "account_id" => "1",
      "document_id" => document_id,
      "s3_key" => key,
      "display_name" => brand || "Codes",
      "brands" => [ brand ].compact,
      "designators" => designators,
      "confirmed" => true,
      "evidence_page" => 1,
      "evidence_text" => "texto de la placa",
      "role" => "equipment"
    }
  end
end
