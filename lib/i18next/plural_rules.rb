# frozen_string_literal: true

module I18next
  # CLDR plural rules, picked the way Intl.PluralRules picks them in Node.
  #
  #   I18next::PluralRules.select("ru", 3)                  # => "few"
  #   I18next::PluralRules.select("en", 2, type: :ordinal)  # => "two"
  #   I18next::PluralRules.categories("ar")                 # => ["zero", "one", "two", "few", "many", "other"]
  class PluralRules
    ORDER = %w[zero one two few many other].freeze

    class << self
      def for(locale, type: :cardinal)
        key = [locale, type.to_sym]
        @cache ||= {}
        @cache[key] ||= new(locale, type: type)
      end

      def select(locale, number, type: :cardinal) = self.for(locale, type: type).select(number)

      def categories(locale, type: :cardinal) = self.for(locale, type: type).categories
    end

    attr_reader :locale, :type, :rule_key

    # Raises InvalidLocaleError for a tag Intl.PluralRules would reject.
    def initialize(locale, type: :cardinal)
      @type = type.to_s == "ordinal" ? "ordinal" : "cardinal"
      @locale = Locale.canonicalize(locale.to_s)
      table = Locale.data[@type]
      @rule_key = find_rules(table)
      @rules = table["rules"][@rule_key].reject { |cat, _| cat == "other" }.map { |cat, expr| [cat, Rule.parse(expr)] }
      present = table["rules"][@rule_key].keys
      @categories = ORDER.select { |c| present.include?(c) }
    end

    # Categories in i18next's suffix order (zero, one, two, few, many, other).
    def categories = @categories.dup

    def select(number)
      operands = Operands.from(number)
      return "other" unless operands

      @rules.each { |category, rule| return category if rule.match?(operands) }
      "other"
    end

    private

    def find_rules(table)
      base = @locale.split(/-[a-wyz0-9]-|-x-/i).first
      return table["overrides"][base] if table["overrides"].key?(base)

      parts = base.split("-")
      parts.length.downto(1) do |n|
        candidate = parts[0, n].join("-")
        return table["overrides"][candidate] if table["overrides"].key?(candidate)
        return candidate if candidate != "und" && table["rules"].key?(candidate)
      end
      "en"
    end

    # The CLDR operands of a number as Intl.PluralRules sees it (at most 3 fraction digits).
    Operands = Struct.new(:n, :i, :v, :w, :f, :t, :e) do
      def self.from(number)
        return nil unless number.is_a?(Numeric) && number.real?

        number = number.to_f unless number.is_a?(Integer) || number.is_a?(Float)
        number = number.to_f if number.is_a?(Integer) && number.abs > 2**53
        exact =
          if number.is_a?(Integer)
            Rational(number.abs)
          else
            return nil unless number.finite?
            return new(0, 0, 0, 0, 0, 0, 0) if number.zero?

            digits, point = Js.shortest_digits(number.abs)
            scale = digits.length - point
            scale.positive? ? Rational(digits.to_i, 10**scale) : Rational(digits.to_i * (10**-scale))
          end
        rounded = exact.round(3, half: :up)
        whole = rounded.floor
        thousandths = ((rounded - whole) * 1000).to_i
        frac = thousandths.zero? ? "" : format("%03d", thousandths).sub(/0+\z/, "")
        # ICU keeps only the lowest 18 integer digits for the i operand.
        i = whole % (10**18)
        f = frac.empty? ? 0 : frac.to_i
        n = frac.empty? ? whole : rounded
        new(n, i, frac.length, frac.length, f, f, 0)
      end
    end

    # One CLDR rule: "n % 10 = 1 and n % 100 != 11 or ...".
    class Rule
      Relation = Struct.new(:operand, :mod, :negate, :ranges)

      def self.parse(expr)
        ors = expr.split(/\s+or\s+/).map do |and_part|
          and_part.split(/\s+and\s+/).map do |rel|
            m = rel.strip.match(/\A([niftvwce])\s*(?:%\s*(\d+))?\s*(!=|=)\s*(.+)\z/) or
              raise ArgumentError, "unsupported plural rule: #{rel}"
            ranges = m[4].split(",").map do |item|
              lo, hi = item.strip.split("..")
              Range.new(Integer(lo), Integer(hi || lo))
            end
            Relation.new(m[1] == "c" ? "e" : m[1], m[2]&.to_i, m[3] == "!=", ranges)
          end
        end
        new(ors)
      end

      def initialize(ors)
        @ors = ors
      end

      def match?(operands)
        @ors.any? { |ands| ands.all? { |rel| relation?(rel, operands) } }
      end

      private

      def relation?(rel, operands)
        value = operands[rel.operand.to_sym]
        value %= rel.mod if rel.mod
        integral = value.is_a?(Integer) || value == value.to_i
        hit = integral && rel.ranges.any? { |r| r.cover?(value.to_i) }
        rel.negate ? !hit : hit
      end
    end
  end
end
