# frozen_string_literal: true

require "json"
require "open3"
require "i18next"

# Runs the scenarios of test/js/compat.mjs with the gem, so results can be compared.
module CompatRunner
  module_function

  JS_DIR = File.expand_path("../js", __dir__)
  UNDEF = { "$undefined" => true }.freeze

  REVERSE = ->(v, *_) { v.is_a?(String) ? v.reverse : v }
  BRACKET = ->(v, *_) { "[#{I18next::Js.make_string(v)}]" }

  IGNORED_OPT_KEYS = %w[interpolationkey lng lngs ns count context replace defaultValue formatParams interpolation
                        returnObjects joinArrays keyPrefix nsSeparator keySeparator ordinal].freeze

  FORMATTERS = {
    "uppercase" => ->(v, _l, _o) { I18next::Js.to_js_string(v).upcase },
    "wrap" => ->(v, _l, o) { "#{o.fetch('left', '(')}#{I18next::Js.to_js_string(v)}#{o.fetch('right', ')')}" },
    "lng" => ->(v, l, _o) { "#{I18next::Js.to_js_string(v)}@#{I18next::Js.make_string(l)}" },
    "fixed" => ->(v, _l, o) { format("%.#{o.fetch('digits', 2)}f", v.to_f) },
    "opt" => lambda { |v, _l, o|
      pairs = o.reject { |k, x| IGNORED_OPT_KEYS.include?(k) || x.is_a?(Hash) || x.is_a?(Array) || x.nil? }.sort_by(&:first)
      "#{I18next::Js.to_js_string(v)}|#{JSON.generate(pairs.map { |k, x| [k, x] })}"
    }
  }.freeze

  def node_available?
    return @node_available if defined?(@node_available)

    _, status = Open3.capture2e("node", "--version")
    @node_available = status.success? && File.directory?(File.join(JS_DIR, "node_modules", "i18next"))
  rescue Errno::ENOENT
    @node_available = false
  end

  def node(*args)
    out, err, status = Open3.capture3("node", File.join(JS_DIR, "compat.mjs"), *args)
    raise "compat.mjs failed: #{err}" unless status.success?

    JSON.parse(out)
  end

  def build(init, log)
    opts = init.dup
    if opts["missingKeyHandler"] == "$record"
      opts["missingKeyHandler"] = ->(lngs, ns, key, fallback, update, _o) { log << [lngs, ns, key, fallback, update] }
    end
    if opts["parseMissingKeyHandler"] == "$parse"
      opts["parseMissingKeyHandler"] = ->(key, dv, _o) { "PARSED:#{key}:#{dv.nil? ? 'undefined' : I18next::Js.to_js_string(dv)}" }
    end
    opts["missingInterpolationHandler"] = ->(_s, m, _o) { "MISSING(#{m[1]})" } if opts["missingInterpolationHandler"] == "$mih"
    opts["returnedObjectHandler"] = ->(key, value, _o) { "OBJECT:#{key}:#{value.length}" } if opts["returnedObjectHandler"] == "$roh"
    if opts["interpolation"].is_a?(Hash) && opts["interpolation"]["escape"] == "$upper"
      opts["interpolation"] = opts["interpolation"].merge("escape" => ->(s) { I18next::Js.to_js_string(s).upcase })
    end
    inst = I18next::Instance.new(opts)
    inst.add_post_processor("reverse", REVERSE)
    inst.add_post_processor("bracket", BRACKET)
    FORMATTERS.each { |name, fn| inst.add_formatter(name, fn) }
    inst
  end

  def run_case(kase)
    log = []
    inst = build(kase["init"], log)
    kase["calls"].map do |method, *args|
      clean(call(inst, log, method, args))
    rescue StandardError, SystemStackError => e
      warn "#{e.class}: #{e.message}\n  #{e.backtrace.first(4).join("\n  ")}" if ENV["COMPAT_DEBUG"]
      { "$error" => true }
    end
  end

  def call(inst, log, method, args)
    case method
    when "t" then inst.t(*args)
    when "exists" then inst.exists?(*args)
    when "changeLanguage"
      inst.change_language(args[0])
      nil
    when "fixedT" then inst.fixed_t(*args[0]).call(*args[1..])
    when "dir" then inst.dir(args[0])
    when "state" then { "language" => inst.language, "languages" => inst.languages, "resolvedLanguage" => inst.resolved_language }
    when "missing" then log.slice!(0..)
    when "getResource" then inst.store.get_resource(*args)
    when "addResourceBundle"
      inst.add_resource_bundle(*args)
      nil
    when "addResource"
      inst.add_resource(*args)
      nil
    when "store" then inst.store.data
    else raise ArgumentError, "unknown call #{method}"
    end
  end

  def clean(value)
    case value
    when I18next::UNDEFINED then UNDEF
    when I18next::Details
      { "res" => clean(value.res), "usedKey" => value.used_key, "exactUsedKey" => value.exact_used_key,
        "usedLng" => value.used_lng, "usedNS" => value.used_ns, "usedParams" => clean(value.used_params) }
    when Hash then value.to_h { |k, v| [k.to_s, clean(v)] }
    when Array then value.map { |v| clean(v) }
    when Float then value.finite? && value == value.floor && value.abs < 2**53 ? value.to_i : value
    else value
    end
  end

  # Values compare like JSON: 2 == 2.0. Inside objects, undefined (from JS) and nil match.
  def same?(a, b, nested = false)
    return true if nested && [a, b].all? { |x| x.nil? || x == UNDEF }

    case a
    when Hash then b.is_a?(Hash) && a.keys.sort == b.keys.sort && a.all? { |k, v| same?(v, b[k], true) }
    when Array then b.is_a?(Array) && a.length == b.length && a.each_with_index.all? { |v, i| same?(v, b[i], nested) }
    when Numeric then b.is_a?(Numeric) && (a == b || (a.respond_to?(:nan?) && a.nan? && b.respond_to?(:nan?) && b.nan?))
    else a == b
    end
  end
end
