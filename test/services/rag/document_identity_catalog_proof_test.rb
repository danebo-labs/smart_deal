# frozen_string_literal: true

require "test_helper"

# A document whose own fields do not name the job's equipment is this job's
# when its confirmed catalog entry names a designator the technician
# reported. Production case 103 (2026-12-11): «codigos de falla v3f», whose
# entry reads KONE V3F16L, was reference only for a KONE V3F16L job.
class Rag::DocumentIdentityCatalogProofTest < ActiveSupport::TestCase
  KEY = "bulk_uploads/3/2026-08-24/codigos de falla v3f.pdf"

  setup do
    @account = accounts(:legacy)
    @uid = SecureRandom.uuid
    @document = KbDocument.create!(account: @account, s3_key: KEY, display_name: "codigos de falla v3f",
      document_uid: @uid, aliases: [])
  end

  test "a fault listing proven by its catalog entry is this job's evidence without a focus" do
    result = with_listing_catalog { apply(job(controller: "V3F16L")) }

    assert_equal :scoped, result.status
    assert_equal "compatible", result.chunks.sole[:identity_applicability]
    assert_includes result.chunks.sole[:content], "77U/N active at same time"
  end

  test "a catalog entry for another designator keeps the listing reference only" do
    result = with_listing_catalog { apply(job(controller: "V3F25")) }

    assert_equal :no_compatible, result.status
    assert_not_includes result.chunks.sole[:content], "77U/N active at same time"
  end

  test "an unconfirmed catalog entry proves nothing" do
    result = with_listing_catalog(confirmed: false) { apply(job(controller: "V3F16L")) }

    assert_equal :no_compatible, result.status
  end

  test "the catalog lists the job's documents the viewer may read" do
    other = accounts(:climb)
    foreign_uid = SecureRandom.uuid
    KbDocument.create!(account: other, s3_key: "bulk_uploads/2/v3f16l-private.pdf", display_name: "V3F16L privado",
      document_uid: foreign_uid, aliases: [])
    foreign = entry(foreign_uid, "bulk_uploads/2/v3f16l-private.pdf", account_id: other.id.to_s)

    found = with_listing_catalog(extra: [ foreign ]) do
      Rag::DocumentIdentityScope.catalog_documents(job(controller: "V3F16L"), viewer_account: @account, limit: 3)
    end

    assert_equal [ @document ], found
  end

  test "a designator the catalog resolved for the technician also finds the job's documents" do
    # The technician said «V3F 16L»; the episode keeps it as V3F16L from the
    # catalog, which is not a retrieval needle.
    episode = job(controller: nil)

    without = with_listing_catalog do
      Rag::DocumentIdentityScope.catalog_documents(episode, viewer_account: @account, limit: 3)
    end
    found = with_listing_catalog do
      Rag::DocumentIdentityScope.catalog_documents(episode, viewer_account: @account, limit: 3, designators: [ "V3F16L" ])
    end

    assert_empty without
    assert_equal [ @document ], found
  end

  # Pilot case 107 (2026-12-12): the technician named only the drive, so
  # the job had no maker or model and no identity of its own.
  test "a job that names only the drive still finds the drive's listing" do
    episode = { "v" => 1, "episode_id" => "ep-v3f", "updated_at" => Time.current.iso8601, "facts" => {
      "controller" => { "status" => "known", "source" => "user", "value" => "V3F16L", "correlation_id" => "query:t1" }
    } }

    found = with_listing_catalog do
      Rag::DocumentIdentityScope.catalog_documents(episode, viewer_account: @account, limit: 3, designators: [ "V3F16L" ])
    end
    other = with_listing_catalog do
      Rag::DocumentIdentityScope.catalog_documents(episode, viewer_account: @account, limit: 3, designators: [ "V3F25" ])
    end

    assert_equal [ @document ], found
    assert_empty other
  end

  test "the catalog says a label names a part when every confirmed document that lists it is a part's" do
    lift = entry(SecureRandom.uuid, "bulk_uploads/3/monospace.pdf", account_id: @account.id.to_s)
      .merge("designators" => [ "MonoSpace", "V3F18" ], "role" => "equipment")

    with_listing_catalog(extra: [ lift ]) do
      catalog = Rag::DocumentIdentityCatalog.current
      assert catalog.component_designator?("V3F16L")
      assert catalog.component_designator?("V3-F16L")
      assert_not catalog.component_designator?("MonoSpace")
      assert_not catalog.component_designator?("V3F18")
      assert_not catalog.component_designator?("V3F99")
    end
    with_listing_catalog(confirmed: false) do
      assert_not Rag::DocumentIdentityCatalog.current.component_designator?("V3F16L")
    end
  end

  # Production case 105 (2026-12-11): three MonoSpace manuals come earlier in
  # the catalog and filled the limit, so the V3F16L fault listing the
  # technician's drive prints was never offered.
  test "the reported drive's listing comes before the lift's manuals under the limit" do
    manuals = Array.new(3) do |index|
      uid = SecureRandom.uuid
      key = "bulk_uploads/3/monospace-#{index}.pdf"
      KbDocument.create!(account: @account, s3_key: key, display_name: "MonoSpace #{index}", document_uid: uid, aliases: [])
      entry(uid, key, account_id: @account.id.to_s).merge("designators" => [ "MonoSpace" ], "role" => "equipment")
    end
    episode = job(controller: "V3F16L")
    episode["facts"]["model"] = { "status" => "known", "source" => "user", "value" => "MonoSpace", "correlation_id" => "query:t1" }

    found = with_listing_catalog(extra: manuals, listing_last: true) do
      Rag::DocumentIdentityScope.catalog_documents(episode, viewer_account: @account, limit: 3, designators: [ "V3F16L" ])
    end

    assert_equal 3, found.size
    assert_equal @document, found.first
  end

  private

  def apply(episode)
    Rag::DocumentIdentityScope.apply([ listing_chunk ], episode, viewer_account: @account)
  end

  def listing_chunk
    uri = "s3://#{KbDocument::KB_BUCKET}/#{KEY}"
    {
      rank: 1,
      content: "Fault 109 / 1012: 77U/N active at same time. Locks elevator.",
      original_source_uri: uri,
      location_uri: "s3://#{KbDocument::KB_BUCKET}/bulk_chunks/3/abc/chunk_p2_1.txt",
      metadata: {
        "account_id" => @account.id.to_s, "document_id" => "abc", "canonical_name" => "codigos de falla v3f",
        "original_filename" => "codigos de falla v3f.pdf", "original_source_uri" => uri, "page_number" => 2
      }
    }
  end

  def job(controller:)
    facts = { "manufacturer" => { "status" => "known", "source" => "user", "value" => "KONE", "correlation_id" => "query:t1" } }
    if controller
      facts["controller"] = { "status" => "known", "source" => "user", "value" => controller, "correlation_id" => "query:t1" }
    end
    { "v" => 1, "episode_id" => "ep-v3f", "updated_at" => Time.current.iso8601, "facts" => facts }
  end

  def entry(uid, key, account_id:, confirmed: true)
    {
      "account_id" => account_id, "document_id" => uid, "s3_key" => key, "display_name" => File.basename(key, ".pdf"),
      "brands" => [ "KONE" ], "designators" => [ "V3F16L" ], "confirmed" => confirmed, "role" => "component",
      "evidence_page" => 1, "evidence_text" => "KONE V3F16L Drive FAULT CODES"
    }
  end

  def with_listing_catalog(confirmed: true, extra: [], listing_last: false, &block)
    listing = entry(@uid, KEY, account_id: @account.id.to_s, confirmed: confirmed)
    documents = listing_last ? [ *extra, listing ] : [ listing, *extra ]
    Rag::DocumentIdentityCatalog.with_catalog(Rag::DocumentIdentityCatalog.new({ "documents" => documents }), &block)
  end
end
