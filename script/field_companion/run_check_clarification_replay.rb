# frozen_string_literal: true

# Live Haiku interpretation and generation through the field-case HTTP route.
# Synthetic SDK Retrieve responses. All local database writes roll back.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_check_clarification_replay")

result = FieldCheckClarificationReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")))
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
