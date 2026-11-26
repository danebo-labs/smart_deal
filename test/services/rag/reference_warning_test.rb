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

  private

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
      "display_name" => brand,
      "brands" => [ brand ],
      "designators" => designators,
      "confirmed" => true,
      "evidence_page" => 1,
      "evidence_text" => "texto de la placa",
      "role" => "equipment"
    }
  end
end
