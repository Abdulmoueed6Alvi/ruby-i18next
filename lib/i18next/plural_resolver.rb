# frozen_string_literal: true

module I18next
  # Picks the plural suffix (_one, _few, _ordinal_two, ...) for a language and count.
  class PluralResolver
    SUFFIX_ORDER = PluralRules::ORDER

    # Used when the language code is not a valid tag (like i18next's dummyRule).
    class DummyRule
      def select(count) = count == 1 ? "one" : "other"
      def categories = %w[one other]
    end
    DUMMY = DummyRule.new.freeze

    def initialize(language_utils, options, logger)
      @language_utils = language_utils
      @options = options
      @logger = logger.create("pluralResolver")
      @cache = {}
    end

    def clear_cache = @cache.clear

    def rule(code, options = {})
      # Intl.PluralRules(undefined) uses the default locale (en in Node).
      code = Js.nullish?(code) ? "en" : code.to_s
      cleaned = Utils.cleaned_code(code == "dev" ? "en" : code)
      type = Js.truthy?(options["ordinal"]) ? :ordinal : :cardinal
      key = [cleaned, type]
      return @cache[key] if @cache.key?(key)

      found = begin
        PluralRules.for(cleaned, type: type)
      rescue InvalidLocaleError
        return DUMMY unless code.match?(/-|_/)

        rule(@language_utils.language_part_from_code(code), options)
      end
      @cache = {} if @cache.size >= 1000
      @cache[key] = found
    end

    def needs_plural?(code, options = {}) = rule(code, options).categories.length > 1

    def plural_forms_of_key(code, key, options = {}) = suffixes(code, options).map { |s| "#{key}#{s}" }

    def suffixes(code, options = {})
      prepend = @options["prepend"]
      ordinal = Js.truthy?(options["ordinal"])
      rule(code, options).categories.sort_by { |c| SUFFIX_ORDER.index(c) }.map do |c|
        "#{prepend}#{ordinal ? "ordinal#{prepend}" : ''}#{c}"
      end
    end

    def suffix(code, count, options = {})
      prepend = @options["prepend"]
      ordinal = Js.truthy?(options["ordinal"])
      count = case count
              when nil then 0
              when true then 1
              when false then 0
              else count
              end
      "#{prepend}#{ordinal ? "ordinal#{prepend}" : ''}#{rule(code, options).select(count)}"
    end
  end
end
