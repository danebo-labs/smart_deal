# frozen_string_literal: true

# Point 2: an identity stated inside an otherwise-unclear turn, while a
# documented_context pending is already open ("mid-case"). No retrieval,
# generation, or production case writes.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_identity_unclear_replay")

result = FieldIdentityUnclearReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")))
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
