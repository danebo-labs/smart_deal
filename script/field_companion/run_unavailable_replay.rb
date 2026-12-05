# frozen_string_literal: true

# Calls Haiku for a synthetic case and decides against a fixed draft. Writes
# local traces only. There is no retrieval, generation, or production case write.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_unavailable_replay")

result = FieldUnavailableReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")))
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
