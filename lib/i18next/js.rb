# frozen_string_literal: true

module I18next
  # Marks a value that is missing (JavaScript's undefined), as opposed to nil (null).
  UNDEFINED = Object.new
  def UNDEFINED.inspect = "I18next::UNDEFINED"
  def UNDEFINED.to_s = "undefined"
  UNDEFINED.freeze

  # Small helpers that copy JavaScript's rules where i18next depends on them.
  module Js
    module_function

    INDEX = /\A(?:0|[1-9][0-9]*)\z/.freeze

    def undefined?(value) = value.equal?(UNDEFINED)

    def nullish?(value) = value.nil? || value.equal?(UNDEFINED)

    def object?(value) = value.is_a?(Hash) || value.is_a?(Array)

    def number?(value) = value.is_a?(Numeric) && !value.is_a?(Complex)

    def truthy?(value)
      case value
      when nil, false, UNDEFINED then false
      when String then !value.empty?
      when Float then !(value.zero? || value.nan?)
      when Numeric then !value.zero?
      else true
      end
    end

    # obj[key] for a Hash (string or symbol keys) or an Array; UNDEFINED when absent.
    def get(obj, key)
      key = key.to_s
      case obj
      when Hash
        return obj[key] if obj.key?(key)
        unless key.empty?
          sym = key.to_sym
          return obj[sym] if obj.key?(sym)
        end
        UNDEFINED
      when Array
        return obj.length if key == "length"
        return obj[key.to_i] if INDEX.match?(key) && key.to_i < obj.length

        UNDEFINED
      else
        UNDEFINED
      end
    end

    def own?(obj, key) = !undefined?(get(obj, key))

    def set(obj, key, value)
      key = key.to_s
      case obj
      when Hash
        if !obj.key?(key) && !key.empty? && obj.key?(key.to_sym)
          obj[key.to_sym] = value
        else
          obj[key] = value
        end
      when Array
        obj[key.to_i] = value if INDEX.match?(key)
      end
      value
    end

    def keys(obj)
      case obj
      when Hash then obj.keys.map(&:to_s)
      when Array then (0...obj.length).map(&:to_s)
      else []
      end
    end

    # String(value) in JavaScript, with null/undefined as "" (i18next's makeString).
    def make_string(value)
      return "" if nullish?(value)

      to_js_string(value)
    end

    def to_js_string(value)
      case value
      when String then value
      when nil then "null"
      when UNDEFINED then "undefined"
      when true then "true"
      when false then "false"
      when Integer then value.to_s
      when Float then number_to_s(value)
      when Array then value.map { |v| nullish?(v) ? "" : to_js_string(v) }.join(",")
      when Hash, Details then "[object Object]"
      when Numeric then value.real? ? number_to_s(value.to_f) : value.to_s
      when Symbol then value.to_s
      else value.to_s
      end
    end

    # Number.prototype.toString() for a Float.
    def number_to_s(num)
      return "NaN" if num.nan?
      return (num.positive? ? "Infinity" : "-Infinity") if num.infinite?
      return "0" if num.zero?

      digits, point = shortest_digits(num.abs)
      k = digits.length
      body =
        if k <= point && point <= 21
          digits + ("0" * (point - k))
        elsif point.positive? && point <= 21
          "#{digits[0, point]}.#{digits[point..]}"
        elsif point > -6 && point <= 0
          "0.#{'0' * -point}#{digits}"
        else
          exp = point - 1
          mantissa = k == 1 ? digits : "#{digits[0]}.#{digits[1..]}"
          "#{mantissa}e#{exp.negative? ? '-' : '+'}#{exp.abs}"
        end
      num.negative? ? "-#{body}" : body
    end

    # Shortest round-trip digits of a positive Float and the position of the decimal
    # point (value = 0.digits * 10**point).
    def shortest_digits(num)
      text = num.to_s
      mantissa, exp = text.split("e")
      whole, frac = mantissa.split(".")
      frac ||= ""
      digits = whole + frac
      point = whole.length + exp.to_i
      stripped = digits.sub(/\A0+/, "")
      point -= digits.length - stripped.length
      stripped = stripped.sub(/0+\z/, "")
      [stripped, point]
    end

    # JSON.stringify for the plain data i18next works with (used for cache keys only).
    def json(value)
      require "json"
      JSON.generate(value)
    rescue StandardError
      value.to_s
    end

    # Number(string) in JavaScript; nil when the result would be NaN.
    def to_number(str)
      s = str.strip
      return 0 if s.empty?

      case s
      when /\A[+-]?Infinity\z/ then s.start_with?("-") ? -Float::INFINITY : Float::INFINITY
      when /\A0[xX]\h+\z/ then s[2..].to_i(16)
      when /\A0[oO][0-7]+\z/ then s[2..].to_i(8)
      when /\A0[bB][01]+\z/ then s[2..].to_i(2)
      when /\A[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?\z/ then Float(s.sub(/\.(?=[eE]|\z)/, ""))
      end
    end

    # parseFloat(string) in JavaScript; nil for NaN.
    def parse_float(str)
      s = str.sub(/\A[\s\u00a0\ufeff]+/, "")
      return (s.start_with?("-") ? -Float::INFINITY : Float::INFINITY) if s.match?(/\A[+-]?Infinity/)

      m = s.match(/\A[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?/)
      m ||= s.match(/\A[+-]?(?:\d+\.?\d*|\.\d+)/)
      return nil unless m

      Float(m[0].sub(/\.(?=[eE]|\z)/, ""))
    end

    # A Float that is a whole number becomes an Integer (Ruby callers expect 2, not 2.0).
    def tidy_number(num)
      return num unless num.is_a?(Float) && num.finite? && num == num.floor && num.abs < 2**53

      num.to_i
    end
  end
end
