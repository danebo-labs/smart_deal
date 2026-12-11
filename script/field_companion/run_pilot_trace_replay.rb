# frozen_string_literal: true

# Live Haiku interpretation and generation for the pilot turns recorded in a
# production trace export, with the passages production retrieved for each one.
# PILOT_TRACE_DIRECTORY points to a bin/pilot_metrics export. All local
# database writes roll back.
abort "Use RAILS_ENV=test for this replay" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_pilot_trace_replay")

result = FieldPilotTraceReplay.run(Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY")),
  trace: Pathname(ENV.fetch("PILOT_TRACE_DIRECTORY")))
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
