# frozen_string_literal: true

module I18next
  # Language code handling: formatting, fallbacks and the lookup order ("de-AT" -> "de" -> fallbacks).
  class LanguageUtils
    def initialize(options, logger)
      @options = options
      @logger = logger.create("languageUtils")
      @formatted = {}
      @hierarchy_cache = {}
    end

    def supported_lngs = @options["supportedLngs"] || false

    def clear_cache
      @formatted.clear
      @hierarchy_cache.clear
    end

    def script_part_from_code(code)
      code = Utils.cleaned_code(code)
      return nil if !code.is_a?(String) || !code.include?("-")

      p = code.split("-", -1)
      return nil if p.length == 2

      p.pop
      return nil if p[-1].casecmp?("x")

      format_language_code(p.join("-"))
    end

    def language_part_from_code(code)
      code = Utils.cleaned_code(code)
      return code if !code.is_a?(String) || code.empty?
      return format_language_code(code) unless code.include?("-")

      format_language_code(code.split("-", -1)[0])
    end

    def format_language_code(code)
      return code unless code.is_a?(String)
      return @formatted[code] if @formatted.key?(code)

      @formatted.clear if @formatted.size >= 1000
      @formatted[code] = format_uncached(code)
    end

    def supported_code?(code)
      code = language_part_from_code(code) if @options["load"] == "languageOnly" || @options["nonExplicitSupportedLngs"]
      list = supported_lngs
      return true if !list || list.empty?
      return list.include?(code) unless list.is_a?(Array)

      formatted = format_language_code(code)
      list.any? { |l| format_language_code(l) == formatted }
    end

    def best_match_from_codes(codes)
      return nil unless codes

      found = nil
      codes.each do |code|
        break if found

        cleaned = format_language_code(code)
        found = cleaned if !@options["supportedLngs"] || supported_code?(cleaned)
      end
      if !found && @options["supportedLngs"]
        codes.each do |code|
          break if found

          sc_only = script_part_from_code(code)
          next found = sc_only if supported_code?(sc_only)

          lng_only = language_part_from_code(code)
          next found = lng_only if supported_code?(lng_only)

          found = @options["supportedLngs"].map { |l| format_language_code(l) }.find do |l|
            next true if l == lng_only
            next false if !l.include?("-") && !lng_only.to_s.include?("-")

            l.include?("-") && !lng_only.to_s.include?("-") && l[0, l.index("-")] == lng_only
          end
        end
      end
      found ||= fallback_codes(@options["fallbackLng"])[0]
      found
    end

    def fallback_codes(fallbacks, code = nil)
      return [] unless Js.truthy?(fallbacks)

      fallbacks = fallbacks.call(code) if fallbacks.respond_to?(:call)
      fallbacks = [fallbacks] if fallbacks.is_a?(String)
      return fallbacks if fallbacks.is_a?(Array)
      return [] unless fallbacks.is_a?(Hash)

      own = ->(k) { k.is_a?(String) && fallbacks.key?(k) ? fallbacks[k] : (k.is_a?(String) && fallbacks.key?(k.to_sym) ? fallbacks[k.to_sym] : nil) }
      return own.call("default") || [] if code.nil? || code == false

      found = own.call(code)
      found = own.call(script_part_from_code(code)) unless Js.truthy?(found)
      found = own.call(format_language_code(code)) unless Js.truthy?(found)
      found = own.call(language_part_from_code(code)) unless Js.truthy?(found)
      found = own.call("default") unless Js.truthy?(found)
      found = [found] if found.is_a?(String)
      found || []
    end

    def to_resolve_hierarchy(code, fallback_code = UNDEFINED)
      fallback = @options["fallbackLng"]
      fallback_key = fallback.is_a?(Array) ? fallback.join("|") : fallback
      if fallback_key != @cached_fallback
        @hierarchy_cache = {}
        @cached_fallback = fallback_key
      end
      cacheable = code.is_a?(String) && (Js.undefined?(fallback_code) || fallback_code == false || fallback_code.is_a?(String)) &&
                  !(Js.undefined?(fallback_code) && fallback.respond_to?(:call))
      cache_key = cacheable ? [code, fallback_code.equal?(UNDEFINED) ? :undefined : fallback_code] : nil
      return @hierarchy_cache[cache_key].dup if cache_key && @hierarchy_cache.key?(cache_key)

      source = fallback_code == false ? [] : fallback_code
      source = @options["fallbackLng"] || [] unless Js.truthy?(source)
      fallbacks = fallback_codes(source, code)
      codes = []
      add = lambda do |c|
        return unless Js.truthy?(c)

        if supported_code?(c)
          codes << c
        else
          @logger.warn("rejecting language code not found in supportedLngs: #{c}")
        end
      end
      if code.is_a?(String) && (code.include?("-") || code.include?("_"))
        add.call(format_language_code(code)) unless @options["load"] == "languageOnly"
        add.call(script_part_from_code(code)) unless %w[languageOnly currentOnly].include?(@options["load"])
        add.call(language_part_from_code(code)) unless @options["load"] == "currentOnly"
      elsif code.is_a?(String)
        add.call(format_language_code(code))
      end
      fallbacks.each do |fc|
        formatted = format_language_code(fc)
        add.call(formatted) unless codes.include?(formatted)
      end
      if cache_key
        @hierarchy_cache = {} if @hierarchy_cache.size >= 1000
        @hierarchy_cache[cache_key] = codes
        return codes.dup
      end
      codes
    end

    private

    def format_uncached(code)
      has_subtags = code.include?("-")
      if has_subtags || @options["cleanCode"] != false
        canonical = begin
          Locale.canonicalize(code)
        rescue InvalidLocaleError
          nil
        end
        if canonical && (has_subtags || canonical.casecmp?(code))
          return @options["lowerCaseLng"] ? canonical.downcase : canonical
        end
        return code.downcase if canonical
      end
      @options["lowerCaseLng"] || (@options["cleanCode"] && !has_subtags) ? code.downcase : code
    end
  end
end
