# frozen_string_literal: true

# Live Haiku through the field-case HTTP route. Synthetic SDK Retrieve.
# Local database writes roll back. Measures whether a backed step is
# published and waited on, and whether an answered check is asked again.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_convergence_replay")

result = FieldConvergenceReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")))
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
