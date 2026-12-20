# frozen_string_literal: true

require "json"

module I18next
  # Raised for a language tag that Intl would reject (RangeError in JavaScript).
  class InvalidLocaleError < ArgumentError; end

  # What i18next gets from Intl.getCanonicalLocales: a check that a tag is well formed,
  # canonical letter case and the common language and region aliases.
  module Locale
    module_function

    DATA_FILE = File.expand_path("data/plurals.json", __dir__)

    def data
      @data ||= JSON.parse(File.read(DATA_FILE))
    end

    LANGUAGE = /\A(?:[a-z]{2,3}|[a-z]{5,8})\z/i.freeze
    SCRIPT = /\A[a-z]{4}\z/i.freeze
    REGION = /\A(?:[a-z]{2}|[0-9]{3})\z/i.freeze
    VARIANT = /\A(?:[a-z0-9]{5,8}|[0-9][a-z0-9]{3})\z/i.freeze
    SINGLETON = /\A[0-9a-wy-z]\z/i.freeze
    EXT_PART = /\A[a-z0-9]{2,8}\z/i.freeze
    PRIVATE_PART = /\A[a-z0-9]{1,8}\z/i.freeze

    # Intl.getCanonicalLocales(tag)[0]; raises InvalidLocaleError when Intl would throw.
    def canonicalize(tag)
      raise InvalidLocaleError, "invalid language tag: #{tag.inspect}" unless tag.is_a?(String) && !tag.empty?

      parts = tag.split("-", -1)
      language = parts.shift
      raise InvalidLocaleError, "invalid language tag: #{tag.inspect}" unless LANGUAGE.match?(language)

      language = language.downcase
      script = region = nil
      script = parts.shift.capitalize if parts.first && SCRIPT.match?(parts.first)
      region = parts.shift.upcase if parts.first && REGION.match?(parts.first)
      variants = []
      variants << parts.shift.downcase while parts.first && VARIANT.match?(parts.first)
      raise InvalidLocaleError, "duplicate variant in #{tag.inspect}" if variants.uniq.length != variants.length

      extensions = parse_extensions(parts, tag)

      alias_to = data["languageAliases"][language]
      if alias_to
        alias_parts = alias_to.split("-")
        language = alias_parts.shift
        alias_parts.each do |p|
          if SCRIPT.match?(p)
            script ||= p
          elsif REGION.match?(p)
            region ||= p
          end
        end
      end
      region = data["regionAliases"].fetch(region, region) if region

      [language, script, region, *variants.sort, *extensions].compact.join("-")
    end

    def parse_extensions(parts, tag)
      out = []
      seen = []
      until parts.empty?
        singleton = parts.shift
        if singleton.casecmp?("x")
          raise InvalidLocaleError, "invalid private use in #{tag.inspect}" if parts.empty? || !parts.all? { |p| PRIVATE_PART.match?(p) }

          out << "x" << parts.map(&:downcase).join("-")
          parts.clear
          break
        end
        raise InvalidLocaleError, "invalid language tag: #{tag.inspect}" unless SINGLETON.match?(singleton)

        singleton = singleton.downcase
        raise InvalidLocaleError, "duplicate extension in #{tag.inspect}" if seen.include?(singleton)

        seen << singleton
        body = []
        body << parts.shift.downcase while parts.first && EXT_PART.match?(parts.first)
        raise InvalidLocaleError, "empty extension in #{tag.inspect}" if body.empty?

        out << [singleton, *body].join("-")
      end
      out
    end

    def valid?(tag)
      canonicalize(tag)
      true
    rescue InvalidLocaleError
      false
    end
  end
end
