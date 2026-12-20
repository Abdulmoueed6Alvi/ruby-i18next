# frozen_string_literal: true

require "json"

module I18next
  # Replaces {{variables}} and resolves $t(nested) keys, as i18next's Interpolator does.
  class Interpolator
    ANY = "[^\\n\\r\\u2028\\u2029]"

    attr_reader :prefix_text, :nesting_prefix_text, :nesting_regexp, :format_separator,
                :escape_value, :escape_fn
    attr_accessor :options

    def initialize(options, logger)
      @logger = logger.create("interpolator")
      @options = options
      @format = nil
      init(options)
    end

    def format_fn=(callable)
      @format = callable
    end

    def init(options = {})
      options["interpolation"] = { "escapeValue" => true } unless options["interpolation"]
      io = options["interpolation"]
      get = ->(k) { v = Js.get(io, k); Js.undefined?(v) ? nil : v }
      @escape_fn = get.call("escape") || ->(v) { Utils.escape(v) }
      @escape_value = get.call("escapeValue").nil? ? true : get.call("escapeValue")
      @use_raw_value_to_escape = get.call("useRawValueToEscape").nil? ? false : get.call("useRawValueToEscape")
      prefix = get.call("prefix")
      suffix = get.call("suffix")
      unescape_suffix = get.call("unescapeSuffix")
      unescape_prefix = get.call("unescapePrefix")
      @prefix = Js.truthy?(prefix) ? Utils.regex_escape(prefix) : "\\{\\{"
      @suffix = Js.truthy?(suffix) ? Utils.regex_escape(suffix) : "\\}\\}"
      @format_separator = Js.truthy?(get.call("formatSeparator")) ? get.call("formatSeparator") : ","
      @unescape_prefix = if Js.truthy?(unescape_suffix) then ""
                         elsif Js.truthy?(unescape_prefix) then Utils.regex_escape(unescape_prefix)
                         else "-"
                         end
      @unescape_suffix = if !@unescape_prefix.empty? then ""
                         elsif Js.truthy?(unescape_suffix) then Utils.regex_escape(unescape_suffix)
                         else ""
                         end
      @prefix_text = Js.truthy?(prefix) ? prefix : "{{"
      nesting_prefix = get.call("nestingPrefix")
      nesting_suffix = get.call("nestingSuffix")
      @nesting_prefix_text = Js.truthy?(nesting_prefix) ? nesting_prefix : "$t("
      @nesting_prefix = Utils.regex_escape(@nesting_prefix_text)
      @nesting_suffix = Utils.regex_escape(Js.truthy?(nesting_suffix) ? nesting_suffix : ")")
      sep = get.call("nestingOptionsSeparator")
      @nesting_options_separator = Js.truthy?(sep) ? sep : ","
      max = get.call("maxReplaces")
      @max_replaces = Js.truthy?(max) ? max : 1000
      @always_format = get.call("alwaysFormat").nil? ? false : get.call("alwaysFormat")
      build_regexps
    end

    def reset = init(@options)

    # A copy with per-call interpolation options (used for t(key, interpolation: {...})).
    def with_options(options)
      copy = dup
      copy.init(options)
      copy
    end

    def interpolate(str, data, lng, options, escape = nil)
      original = str
      default_data = Js.get(@options["interpolation"] || {}, "defaultVariables")
      default_data = {} unless Js.truthy?(default_data)
      key_separator = @options["keySeparator"]
      ignore_json = @options.key?("ignoreJSONStructure") ? @options["ignoreJSONStructure"] : true
      handle_format = lambda do |key|
        unless key.include?(@format_separator)
          path = deep_find_with_defaults(data, default_data, key, key_separator, ignore_json)
          next @always_format ? call_format(path, nil, lng, merge_options(options, data, key)) : path
        end
        p = key.split(@format_separator, -1)
        k = p.shift.strip
        f = p.join(@format_separator).strip
        call_format(deep_find_with_defaults(data, default_data, k, key_separator, ignore_json), f, lng, merge_options(options, data, k))
      end
      missing_handler = Js.get(options || {}, "missingInterpolationHandler")
      missing_handler = @options["missingInterpolationHandler"] unless missing_handler.respond_to?(:call)
      skip_on_variables = option_skip_on_variables(options)
      return str if str.is_a?(String) && !str.include?(@prefix_text)

      if escape.nil?
        escape = ->(val) { @escape_value ? @escape_fn.call(val) : val }
        if str.is_a?(String) && str.include?(@nesting_prefix_text)
          options_regexp = Regexp.new("#{Utils.regex_escape(@nesting_options_separator)}[ ]*\\{")
          out = +""
          last_end = 0
          pos = 0
          while (nesting = @nesting_regexp.match(str, pos))
            pos = nesting.end(0)
            pos += 1 if nesting.end(0) == nesting.begin(0)
            inner = nesting.begin(0) + @nesting_prefix_text.length
            opts = options_regexp.match(nesting[1])
            start = opts ? inner + opts.begin(0) + opts[0].length - 1 : -1
            end_at = inner + (nesting[1].rindex("}") || -1) + 1
            next unless start != -1 && end_at > start && !str[start..].start_with?(@prefix_text)

            out << Js.make_string(interpolate(str[last_end...start], data, lng, options, escape)) << str[start...end_at]
            last_end = end_at
          end
          return out + Js.make_string(interpolate(str[last_end..], data, lng, options, escape)) if last_end.positive?
        end
      end
      return str unless str.is_a?(String)

      todos = [[@regexp_unescape, ->(v) { v }], [@regexp, escape]]
      unescaped_values = []
      shift = 0
      todos.each do |regex, safe_value_fn|
        replaces = 0
        last_index = 0
        while (match = regex.match(str, last_index))
          match_index = match.begin(0)
          match_end = match.end(0)
          at = match_index - shift
          written = unescaped_values.find { |s, e| at >= s && at < e }
          if written
            last_index = written[1] + shift
            next
          end
          matched_var = match[1].strip
          value = handle_format.call(matched_var)
          last_index = match_end
          if Js.undefined?(value)
            if missing_handler.respond_to?(:call)
              temp = missing_handler.call(str, [match[0], match[1]], options)
              value = temp.is_a?(String) ? temp : ""
            elsif options.is_a?(Hash) && Js.own?(options, matched_var.split(@format_separator, -1)[0].to_s.strip)
              value = ""
            elsif skip_on_variables
              @logger.once("#{original}\u0000#{match[0]}", :warn, "missed to pass in variable #{matched_var} for interpolating #{original}")
              next
            else
              @logger.warn("missed to pass in variable #{matched_var} for interpolating #{str}")
              value = ""
            end
          elsif !value.is_a?(String) && !@use_raw_value_to_escape
            value = Js.make_string(value)
          end
          safe_value = Js.make_string(safe_value_fn.call(value))
          str = str[0, match_index] + safe_value + str[match_end..]
          if skip_on_variables
            if regex.equal?(@regexp_unescape)
              unescaped_values << [match_index, match_index + safe_value.length]
            else
              shift += safe_value.length - match[0].length
            end
            last_index = match_end + safe_value.length - match[0].length
          else
            last_index = 0
          end
          replaces += 1
          break if replaces >= @max_replaces
        end
      end
      str
    end

    # fc is called with (key, options) and returns the nested translation.
    def nest(str, fc, options = {})
      return str if str.is_a?(String) && !str.include?(@nesting_prefix_text)
      return str unless str.is_a?(String)

      out = +""
      last_end = 0
      pos = 0
      while (match = @nesting_regexp.match(str, pos))
        pos = match.end(0)
        pos += 1 if match.end(0) == match.begin(0)
        inner = match[1]
        cloned = options.dup
        replace = cloned["replace"]
        cloned = replace.transform_keys(&:to_s) if replace.is_a?(Hash)
        cloned["applyPostProcessor"] = false
        cloned.delete("defaultValue")
        formatters = []
        key_end = inner.match?(/\{.*\}/m) ? inner.rindex("}") + 1 : (inner.index(@format_separator) || -1)
        if key_end != -1
          formatters = Utils.split_formats(inner[key_end..], @format_separator).map(&:strip).reject(&:empty?)
          inner = inner[0, key_end]
        end
        key, cloned = handle_has_options(inner.strip, cloned, options)
        value = fc.call(key, cloned)
        return value if Js.truthy?(value) && match[0] == str && !value.is_a?(String)

        value = Js.make_string(value) unless value.is_a?(String)
        if value.empty?
          @logger.warn("missed to resolve #{inner} for nesting #{str}")
          value = ""
        end
        unless formatters.empty?
          fmt_options = options.merge("interpolationkey" => inner.strip)
          value = formatters.reduce(value.strip) { |v, f| call_format(v, f, options["lng"], fmt_options) }
        end
        out << str[last_end...match.begin(0)] << Js.make_string(value)
        last_end = match.end(0)
      end
      last_end.positive? ? out + str[last_end..] : str
    end

    def escape_nesting_options_value(value)
      Js.make_string(value).gsub(/["'\\&<>\u0000-\u001f]/) { |c| format("\\u%04x", c.ord) }
    end

    private

    def build_regexps
      @regexp = Regexp.new("#{@prefix}(#{ANY}+?)#{@suffix}")
      @regexp_unescape = Regexp.new("#{@prefix}#{@unescape_prefix}(#{ANY}+?)#{@unescape_suffix}#{@suffix}")
      @nesting_regexp = Regexp.new(
        "#{@nesting_prefix}((?:[^()\"']|\"[^\"]*\"|'[^']*'|\\((?:[^()\"']|\"[^\"]*\"|'[^']*')*\\))*?)#{@nesting_suffix}"
      )
    end

    def option_skip_on_variables(options)
      per_call = options.is_a?(Hash) ? Js.get(Js.get(options, "interpolation").then { |v| v.is_a?(Hash) ? v : {} }, "skipOnVariables") : UNDEFINED
      return per_call unless Js.undefined?(per_call)

      v = Js.get(@options["interpolation"] || {}, "skipOnVariables")
      Js.undefined?(v) ? nil : v
    end

    def merge_options(options, data, key)
      merged = options.is_a?(Hash) ? options.dup : {}
      merged.merge!(data.transform_keys(&:to_s)) if data.is_a?(Hash)
      merged["interpolationkey"] = key
      merged
    end

    def call_format(value, format, lng, options)
      return value unless @format

      @format.call(value, format, lng, options)
    end

    def deep_find_with_defaults(data, default_data, key, key_separator, ignore_json)
      path = Utils.get_path_with_defaults(data, default_data, key)
      if Js.nullish?(path) && ignore_json && key.is_a?(String)
        path = Utils.deep_find(data, key, key_separator.nil? ? "." : key_separator)
        path = Utils.deep_find(default_data, key, key_separator.nil? ? "." : key_separator) if Js.undefined?(path)
      end
      path
    end

    def handle_has_options(key, inherited, options)
      sep = @nesting_options_separator
      return [key, inherited] unless key.include?(sep)

      pieces = key.split(Regexp.new("#{Utils.regex_escape(sep)}[ ]*\\{"), -1)
      template = "{#{pieces[1].nil? ? 'undefined' : pieces[1]}"
      key = pieces[0]
      options_string = nil
      parse = lambda do |escape|
        options_string = Js.make_string(interpolate(template, inherited, options["lng"], options, escape))
        singles = options_string.count("'")
        doubles = options_string.count('"')
        options_string = options_string.tr("'", '"') if (singles.even? && doubles.zero?) || doubles.odd?
        JSON.parse(options_string)
      end
      begin
        parsed = parse.call(->(v) { escape_nesting_options_value(v) })
        raise JSON::ParserError, "not an object" unless parsed.is_a?(Hash)

        verbatim = @escape_value ? parsed.keys.select { |k| k.start_with?("defaultValue") || k == "joinArrays" } : []
        unless verbatim.empty?
          escaped = parse.call(->(v) { escape_nesting_options_value(@escape_fn.call(v)) })
          verbatim.each { |k| parsed[k] = escaped[k] }
        end
        cloned = inherited ? inherited.merge(parsed) : parsed
      rescue JSON::ParserError, EncodingError => e
        @logger.warn("failed parsing options string in nesting for key #{key}", e.message)
        return ["#{key}#{sep}#{options_string}", inherited]
      end
      dv = cloned["defaultValue"]
      cloned.delete("defaultValue") if dv.is_a?(String) && dv.include?(@prefix)
      [key, cloned]
    end
  end
end
