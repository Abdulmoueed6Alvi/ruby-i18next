# frozen_string_literal: true

require "test_helper"

# Runs the same scenarios through i18next 27.2.15 (Node) and through this gem, and
# expects the same answers for every call.
class CompatTest < Minitest::Test
  include NodeHelper

  SCENARIOS = File.expand_path("fixtures/scenarios.json", __dir__)

  def compare(cases)
    calls = 0
    cases.each do |kase|
      mine = CompatRunner.run_case(kase)
      kase["results"].each_with_index do |want, i|
        calls += 1
        assert CompatRunner.same?(want, mine[i]),
               "#{kase['name'] || 'random case'}: #{kase['calls'][i].to_json}\n" \
               "init: #{kase['init'].reject { |k, _| k == 'resources' }.to_json}\n" \
               "i18next: #{want.to_json}\nruby:    #{mine[i].to_json}"
      end
    end
    calls
  end

  def test_hand_written_scenarios
    require_node!
    calls = compare(CompatRunner.node(SCENARIOS))
    assert_operator calls, :>, 200
  end

  def test_random_scenarios
    require_node!
    seeds = ENV.fetch("I18NEXT_SEEDS", "1,2,3").split(",")
    count = ENV.fetch("I18NEXT_CASES", "300")
    calls = seeds.sum { |seed| compare(CompatRunner.node("--random", seed, count)) }
    assert_operator calls, :>, 1000
  end
end
