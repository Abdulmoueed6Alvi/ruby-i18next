# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
$LOAD_PATH.unshift __dir__

require "minitest/autorun"
require "i18next"
require "support/compat_runner"

module NodeHelper
  # Compatibility tests need Node.js and `npm install` in test/js. They are skipped
  # without them, unless I18NEXT_REQUIRE_JS=1 (as in CI), which makes them fail instead.
  def require_node!
    return if CompatRunner.node_available?

    flunk "Node.js and test/js/node_modules are required (I18NEXT_REQUIRE_JS=1)" if ENV["I18NEXT_REQUIRE_JS"] == "1"
    skip "Node.js or test/js/node_modules missing"
  end

  def node_json(script, *args)
    out, err, status = Open3.capture3("node", File.join(CompatRunner::JS_DIR, script), *args)
    raise "#{script} failed: #{err}" unless status.success?

    JSON.parse(out)
  end
end
