# frozen_string_literal: true

require "test_helper"

# Equipment identity in the pilot turns of 2026-12-10: "TKE", "Thyssen" and
# "ThyssenKrupp" name one manufacturer; "es un equiop Kone" and "es un errro"
# ended the turn with "Puedes seguir con lo que ya me contaste."; and a
# mention of "errro" replaced the stored code E043.
class Rag::ManufacturerIdentityGroundingTest < ActiveSupport::TestCase
  setup { @episode = Rag::ActiveEpisode.open(correlation_id: "query:report", now: Time.current) }

  test "aliases name one manufacturer whatever the case" do
    %w[TKE tke Thyssen THYSSEN thyseen ThyssenKrupp].each do |name|
      assert_equal "ThyssenKrupp", Rag::ManufacturerAliases.canonical(name), name
    end
    assert_equal "OTIS", Rag::ManufacturerAliases.canonical("LG-OTIS")
    assert_equal "Fuji", Rag::ManufacturerAliases.canonical("Fuji")
  end

  test "the manufacturer names in a turn keep the technician's words" do
    assert_equal [ { "written" => "Kone", "manufacturer" => "KONE" } ], Rag::ManufacturerAliases.mentions("es un equiop Kone.")
    assert_equal [ { "written" => "TK Elevator", "manufacturer" => "ThyssenKrupp" } ], Rag::ManufacturerAliases.mentions("es un TK Elevator")
    assert_empty Rag::ManufacturerAliases.mentions("es un errro")
  end

  test "catalog brands written two ways resolve to one manufacturer" do
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      entry("a", [ "Thyssen" ]), entry("b", [ "ThyssenKrupp" ])
    ] })

    resolution = catalog.resolve_brand("TKE")

    assert_equal :exact, resolution.status
    assert_equal "Thyssen", resolution.manufacturer
    assert_equal "Thyssen", catalog.sole_confirmed_brand("MCP7")
  end

  test "the interpreter receives the manufacturer names of the turn and must decide code focus" do
    interpreter = Rag::TurnInterpreter.new(turn: "es un equiop Kone", episode: @episode, viewer_account: nil,
      correlation_id: "query:kone", attribution: nil, client: nil, catalog: nil, session: FieldCases::TurnContext.new(conversation_history: []))

    assert_equal [ { "written" => "Kone", "manufacturer" => "KONE" } ], interpreter.send(:work_context)["manufacturer_names"]
    assert_includes Rag::TurnPerception.tool_schema(contextual: true)[:required], "code_focus"
  end

  test "meta with code focus on a stored code is a technical turn" do
    stored_code
    indexed = perceive("es un errro", "move" => "meta", "code_focus" => true)

    assert_equal "report", indexed.payload["move"]
    assert indexed.diagnosis.code_focus?
  end

  test "meta without code focus stays meta" do
    stored_code

    assert_equal "meta", perceive("gracias", "move" => "meta", "code_focus" => false).payload["move"]
  end

  test "a mention does not replace a different stored code" do
    stored_code
    indexed = perceive("es un errro", "move" => "follow_up", "code_focus" => true,
      "identities" => [ { "span" => "errro", "act" => "mention", "slot_hint" => "fault_code" } ])

    assert_empty indexed.payload["assertions"].select { |item| item["act"] == "assert" }
  end

  test "a phrase asserted as the fault code is a mention, not a new code" do
    stored_code
    message = "es un errro"
    indexed = perceive(message, "move" => "follow_up", "code_focus" => true,
      "identities" => [ { "span" => message, "act" => "assert", "slot_hint" => "fault_code" } ])
    perception = Rag::TurnPerception.build(indexed.payload, turn: message, episode: @episode, catalog: nil,
      viewer_account: nil, indexed: indexed)

    assert_empty perception.facts.select { |item| item.slot == "fault_code" }
    assert_includes perception.adjustments.pluck("rule"), "fault_code_not_a_label"
  end

  test "a mention of the reported code with no stored code is still the fault" do
    indexed = perceive("En el historial quedó E043.", "move" => "report", "code_focus" => true,
      "identities" => [ { "span" => "E043", "act" => "mention", "slot_hint" => "fault_code" } ])

    assert_equal [ "E043" ], indexed.payload["assertions"].select { |item| item["act"] == "assert" }.pluck("span")
  end

  private

  def entry(id, brands)
    { "account_id" => "3", "document_id" => id, "s3_key" => "s3://bucket/#{id}.pdf", "display_name" => id,
      "brands" => brands, "designators" => [ "MCP7" ], "generic" => false, "confirmed" => true }
  end

  def stored_code
    @episode.write_fact!("fault_code", status: "known", value: "E043", source: "user", correlation_id: "query:report",
      at: Time.current.iso8601)
  end

  def perceive(message, overrides)
    raw = {
      "move" => "report", "clarification_target" => nil, "replies" => [], "checks" => [], "observations" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 },
      "new_work_evidence" => -1, "search" => [], "identities" => []
    }.merge(overrides)
    Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(message), episode: @episode, turn: message, explicit_case: true)
  end
end
