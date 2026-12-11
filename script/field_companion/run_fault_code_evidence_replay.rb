# frozen_string_literal: true

# Live Haiku interpretation and generation for the fault-code demo turns of
# 2026-12-11, with the passages production retrieved for each one and the
# documents' chunk folders mirrored read-only from the bucket.
#   FAULT_CODE_LEGACY_TRACE, FAULT_CODE_PILOT_TRACE: bin/pilot_metrics exports
#   FAULT_CODE_MIRROR: folder holding bulk_chunks/<account>/<document>/
#   IDENTITY_REPLAY_DIRECTORY: new folder for the results
# All local database writes roll back.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"
abort "Set BEDROCK_INFERENCE=blocked, as production runs" unless Rag::InferencePolicy.blocked?
# The traces name production's bucket; S3 and Retrieve are served locally.
abort "Set KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination" unless KbDocument::KB_BUCKET == "multimodal-source-destination"

require Rails.root.join("test/support/field_fault_code_evidence_replay")

result = FieldFaultCodeEvidenceReplay.run(
  Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")),
  traces: { legacy: Pathname(ENV.fetch("FAULT_CODE_LEGACY_TRACE")), pilot: Pathname(ENV.fetch("FAULT_CODE_PILOT_TRACE")) },
  mirror: Pathname(ENV.fetch("FAULT_CODE_MIRROR"))
)
summary = result.merge("live" => result["live"].map { |row| row.except("published", "pages_located") })
puts JSON.pretty_generate(summary)
exit(result.fetch("passed") ? 0 : 2)
