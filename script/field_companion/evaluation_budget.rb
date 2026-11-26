# frozen_string_literal: true

require "bigdecimal"
require "json"
require "fileutils"

# Shared ceiling for this assignment: product, simulated technician and judge.
# A call that would pass the ceiling is not started. The ledger is local and
# is not part of the application.
module Stage1Live
  module EvaluationBudget
    module_function

    # 16 USD covers the ledger already spent plus the acceptance run:
    # 24 episodes, two reruns of the failing styles, and one final pass.
    CAP = BigDecimal("16")
    PATH = File.expand_path("../../tmp/field_companion/diagnostic_evaluation_budget.json", __dir__)

    def spent
      return BigDecimal("0") unless File.file?(PATH)

      BigDecimal(read_body.fetch("spent_usd", 0).to_s)
    end

    def room
      left = CAP - spent
      left.negative? ? BigDecimal("0") : left
    end

    def accept?(projected)
      spent + BigDecimal(projected.to_s) <= CAP
    end

    def read_body
      File.open(PATH, File::RDONLY) do |file|
        file.flock(File::LOCK_SH)
        raw = file.read.to_s
        raise JSON::ParserError, "empty ledger" if raw.strip.empty?

        JSON.parse(raw)
      end
    rescue JSON::ParserError
      sleep 0.05
      File.open(PATH, File::RDONLY) do |file|
        file.flock(File::LOCK_SH)
        JSON.parse(file.read)
      end
    end

    def commit(amount, source:, meta: nil)
      FileUtils.mkdir_p(File.dirname(PATH))
      File.open(PATH, File::RDWR | File::CREAT, 0o644) do |file|
        file.flock(File::LOCK_EX)
        raw = file.read
        body = raw.to_s.strip.empty? ? { "spent_usd" => 0, "calls" => [] } : JSON.parse(raw)
        total = BigDecimal(body.fetch("spent_usd", 0).to_s) + BigDecimal(amount.to_s)
        call = { "source" => source, "cost_usd" => BigDecimal(amount.to_s).to_f }
        call["meta"] = meta if meta
        body["spent_usd"] = total.to_f
        body["calls"] = Array(body["calls"]) << call
        file.rewind
        file.truncate(0)
        file.write(JSON.generate(body))
        total
      end
    end
  end
end
