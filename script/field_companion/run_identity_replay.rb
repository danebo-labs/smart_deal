# frozen_string_literal: true

# Uses Haiku with synthetic field reports. Writes traces locally, with no
# retrieval, generation, or production case writes.
require Rails.root.join("test/support/field_identity_replay")

abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

mode = ENV.fetch("IDENTITY_REPLAY_SCENARIO", "identity")
turns = { "identity" => FieldIdentityReplay::TURNS, "memory" => FieldIdentityReplay::MEMORY_TURNS }.fetch(mode)
result = FieldIdentityReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")), turns:)
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
