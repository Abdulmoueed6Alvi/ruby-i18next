# frozen_string_literal: true

module I18next
  # Runs "{{value, format(options)}}" formats. i18next's built-in formats use the browser's
  # Intl API, which Ruby does not have, so register the ones you use with #add or #add_cached.
  class Formatter
    attr_reader :formats

    def initialize(logger, options = {})
      @logger = logger.create("formatter")
      @format_separator = Js.get(options["interpolation"] || {}, "formatSeparator")
      @format_separator = "," unless @format_separator.is_a?(String) && !@format_separator.empty?
      @formats = {}
    end

    # The block gets (value, lng, options) and returns the formatted value.
    def add(name, callable = nil, &block)
      fn = callable || block
      @formats[name.to_s.downcase.strip] = ->(value, lng, options) { fn.call(value, lng, options) }
    end

    # The block gets (lng, options) and returns a callable that formats one value; it is
    # cached per language and options.
    def add_cached(name, callable = nil, &block)
      factory = callable || block
      cache = {}
      @formats[name.to_s.downcase.strip] = lambda do |value, lng, options|
        key_options = options
        ikey = options["interpolationkey"]
        if ikey && !Js.undefined?(Js.get(options, ikey))
          key_options = options.merge(ikey => nil)
        end
        key = "#{lng}#{Js.json(key_options.reject { |_, v| v.respond_to?(:call) })}"
        fn = cache[key] ||= begin
          cache.delete(cache.keys.first) if cache.size >= 1000
          factory.call(Utils.cleaned_code(lng), options)
        end
        fn.call(value)
      end
    end

    def format(value, format, lng, options = {})
      return value unless Js.truthy?(format)
      return value if Js.nullish?(value)

      Utils.split_formats(format, @format_separator).reduce(value) do |memo, f|
        name, format_options = parse_format(f)
        fn = @formats[name]
        unless fn
          @logger.warn("there was no format function for #{name}")
          next memo
        end
        begin
          params = Js.get(options, "formatParams")
          val_options = Js.object?(params) ? Js.get(params, options["interpolationkey"].to_s) : UNDEFINED
          val_options = {} unless val_options.is_a?(Hash)
          val_options = val_options.transform_keys(&:to_s)
          l = [val_options["locale"], val_options["lng"], options["locale"], options["lng"], lng].find { |x| Js.truthy?(x) }
          fn.call(memo, l, format_options.merge(options).merge(val_options))
        rescue StandardError => e
          @logger.warn(e.message)
          memo
        end
      end
    end

    # "currency(EUR)" -> ["currency", {"currency" => "EUR"}]; "number(minimumFractionDigits: 2)".
    def parse_format(str)
      trimmed = str.strip
      name = trimmed.downcase
      options = {}
      open = trimmed.index("(")
      if open
        name = trimmed[0, open].downcase.strip
        close = trimmed.rindex(")")
        opt_str = close && close > open ? trimmed[(open + 1)...close] : trimmed[(open + 1)..]
        if name == "currency" && !opt_str.include?(":")
          options["currency"] = opt_str.strip
        elsif name == "relativetime" && !opt_str.include?(":")
          options["range"] = opt_str.strip
        else
          opt_str.split(";", -1).each do |opt|
            next if opt.empty?

            key, *rest = opt.split(":", -1)
            key ||= ""
            val = rest.join(":").strip.gsub(/\A'+|'+\z/, "")
            k = key.strip
            options[k] = val unless Js.truthy?(options[k])
            options[k] = false if val == "false"
            options[k] = true if val == "true"
            if !Js.to_number(val).nil? && !val.strip.empty?
              num = Js.parse_float(val)
              options[k] = num.nil? ? Float::NAN : Js.tidy_number(num)
            end
          end
        end
      end
      [name, options]
    end
  end
end
