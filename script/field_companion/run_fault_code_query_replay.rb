# frozen_string_literal: true

# Live Haiku interpretation and generation for the pilot's fault-code turns of
# 2026-12-10. Records the Retrieve query each turn sends. Synthetic Retrieve
# responses; all local database writes roll back.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_fault_code_query_replay")

result = FieldFaultCodeQueryReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")))
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
