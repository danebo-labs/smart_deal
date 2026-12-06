# frozen_string_literal: true

# Runs Haiku and the production turn classification and routing on a synthetic
# case. It does not call retrieval or generation or write a production case.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_turn_activity_replay")

result = FieldTurnActivityReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")))
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
