# frozen_string_literal: true

require "test_helper"

# A fault-code turn: the located row pages go first in the evidence, pass the
# same identity scope as the retrieved chunks, and replace a retrieved copy.
class BedrockRagServiceFaultCodePagesTest < ActiveSupport::TestCase
  Located = Struct.new(:chunks) do
    def call(**)
      Rag::FaultCodePageLocator::Result.new(chunks: chunks, trace: { "result" => "located" })
    end
  end

  setup do
    @account = accounts(:legacy)
    @service = BedrockRagService.new(account: @account)
    @service.instance_variable_set(:@companion_code_search,
      Rag::FaultCodeRetrieval::Result.new(query: "MONARCH error 42", trigger: "code_reported_this_turn", code: "error 42",
        equipment: [ "MONARCH" ], observations: []))
    @episode = { "v" => 1, "episode_id" => "ep-m42", "updated_at" => Time.current.iso8601, "facts" => {
      "manufacturer" => { "status" => "known", "source" => "user", "value" => "MONARCH", "correlation_id" => "query:t1" }
    } }
  end

  test "the row page goes first and a retrieved copy is not repeated" do
    row = passage("Monarch nice 3000 fallas-1", 16, "Err42 Desconexión de cerradura de puerta")
    retrieved = [ passage("Monarch nice 3000 fallas-1", 7, "Err05 Err06"), row.merge(score: 0.4) ]

    result = with_located([ row.merge(score: 1.0) ]) { pages(retrieved) }

    assert_equal [ 16, 7 ], result.map { |chunk| chunk[:metadata]["page_number"] }
    assert_equal "compatible", result.first[:identity_applicability]
  end

  test "a located page of another maker's manual stays out" do
    foreign = passage("Otis GEN2 fault codes", 3, "Err42 en otro equipo")
    retrieved = [ passage("Monarch nice 3000 fallas-1", 7, "Err05 Err06") ]

    result = with_located([ foreign ]) { pages(retrieved) }

    assert_equal [ 7 ], result.map { |chunk| chunk[:metadata]["page_number"] }
  end

  test "without located pages the evidence is unchanged" do
    retrieved = [ passage("Monarch nice 3000 fallas-1", 7, "Err05 Err06") ]

    assert_equal retrieved, with_located([]) { pages(retrieved) }
  end

  private

  def pages(chunks)
    identity = Rag::EquipmentIdentity.from_episode(@episode)
    @service.send(:with_fault_code_pages, chunks, identity: identity, episode: @episode, correlation_id: "query:t1",
      attribution: { account_id: @account.id })
  end

  def with_located(chunks)
    locator = Located.new(chunks)
    @service.define_singleton_method(:fault_code_page_locator) { |*| locator }
    yield
  end

  def passage(name, page, text)
    source = "s3://#{KbDocument::KB_BUCKET}/bulk_uploads/1/#{name}.pdf"
    { content: text, score: 0.5, location_uri: "s3://#{KbDocument::KB_BUCKET}/bulk_chunks/1/#{name.parameterize}/chunk_p#{page}_1.txt",
      metadata: { "account_id" => @account.id.to_s, "canonical_name" => name, "original_filename" => "#{name}.pdf",
        "original_source_uri" => source, "page_number" => page } }
  end
end
