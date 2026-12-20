# frozen_string_literal: true

module I18next
  # What t() returns with return_details: true.
  Details = Struct.new(:res, :used_key, :exact_used_key, :used_lng, :used_ns, :used_params, keyword_init: true)

  # Raised when $t() nesting goes around in a loop (i18next itself overflows the stack).
  class NestingError < StandardError; end

  # The heart of i18next: key lookup with namespaces, fallbacks, plurals, context,
  # objects, interpolation and nesting.
  class Translator
    include EventEmitter

    MAX_NESTING_DEPTH = 100

    NOT_OBJECT_KEYS = %w[defaultValue ordinal context replace lng lngs fallbackLng ns keySeparator nsSeparator
                         returnObjects returnDetails joinArrays postProcess interpolation].freeze

    attr_accessor :language, :options
    attr_reader :services

    def initialize(services, options)
      super()
      @services = services
      @options = options
      @options["keySeparator"] = "." unless @options.key?("keySeparator")
      @logger = services[:logger].create("translator")
    end

    def change_language(lng)
      @language = lng if Js.truthy?(lng)
    end

    def exists?(key, opt = {})
      return false if key.nil?

      resolved = resolve(key, opt)
      return false if Js.undefined?(resolved[:res])
      return false if opt["returnObjects"] == false && handle_as_object?(resolved[:res])

      true
    end

    def extract_from_key(key, opt)
      ns_separator = opt.key?("nsSeparator") ? opt["nsSeparator"] : @options["nsSeparator"]
      ns_separator = ":" if ns_separator.nil?
      key_separator = opt.key?("keySeparator") ? opt["keySeparator"] : @options["keySeparator"]
      namespaces = [opt["ns"], @options["defaultNS"]].find { |v| Js.truthy?(v) } || []
      would_check = Js.truthy?(ns_separator) && key.include?(ns_separator)
      seems_natural = would_check && !Js.truthy?(@options["userDefinedKeySeparator"]) && !Js.truthy?(opt["keySeparator"]) &&
                      !Js.truthy?(@options["userDefinedNsSeparator"]) && !Js.truthy?(opt["nsSeparator"]) &&
                      !Utils.looks_like_object_path?(key, ns_separator, key_separator)
      if would_check && !seems_natural
        return { key: key, namespaces: Array(namespaces) } if key.match?(interpolator.nesting_regexp)

        parts = key.split(ns_separator, -1)
        if ns_separator != key_separator || @options["ns"].include?(parts[0])
          namespaces = parts.shift
        end
        key = parts.join(key_separator == false ? ns_separator : key_separator.to_s)
      end
      { key: key, namespaces: namespaces.is_a?(String) ? [namespaces] : Array(namespaces) }
    end

    def translate(keys, opt = {}, last_key = nil)
      opt = opt.dup
      return "" if keys.nil?

      keys = [keys.to_s] unless keys.is_a?(Array)
      keys = keys.map(&:to_s)
      return_details = opt.key?("returnDetails") ? opt["returnDetails"] : @options["returnDetails"]
      key_separator = opt.key?("keySeparator") ? opt["keySeparator"] : @options["keySeparator"]
      extracted = extract_from_key(keys[-1], opt)
      key = extracted[:key]
      namespaces = extracted[:namespaces]
      namespace = namespaces[-1]
      ns_separator = opt.key?("nsSeparator") ? opt["nsSeparator"] : @options["nsSeparator"]
      ns_separator = ":" if ns_separator.nil?
      lng = Js.truthy?(opt["lng"]) ? opt["lng"] : @language
      append_ns_cimode = Js.truthy?(opt["appendNamespaceToCIMode"]) || Js.truthy?(@options["appendNamespaceToCIMode"])
      if lng.is_a?(String) && lng.downcase == "cimode"
        res = append_ns_cimode ? "#{namespace}#{ns_separator}#{key}" : key
        return return_details ? details(res, key, key, lng, namespace, opt) : res
      end

      resolved = resolve(keys, opt)
      res = resolved[:res]
      res_used_key = Js.truthy?(resolved[:used_key]) ? resolved[:used_key] : key
      res_exact_used_key = Js.truthy?(resolved[:exact_used_key]) ? resolved[:exact_used_key] : key
      join_arrays = opt.key?("joinArrays") ? opt["joinArrays"] : @options["joinArrays"]
      needs_plural = opt.key?("count") && !opt["count"].is_a?(String)
      has_default = self.class.default_value?(opt)
      sep = @options["pluralSeparator"]
      default_suffix = needs_plural ? plural_resolver.suffix(lng, opt["count"], opt) : ""
      ordinal_fallback_suffix = Js.truthy?(opt["ordinal"]) && needs_plural ? plural_resolver.suffix(lng, opt["count"], { "ordinal" => false }) : ""
      needs_zero = needs_plural && !Js.truthy?(opt["ordinal"]) && zero?(opt["count"])
      other_default = opt.key?("defaultValue") && !opt["defaultValue"].nil? ? opt["defaultValue"] : nil
      if other_default.nil? && needs_plural
        other_default = opt["defaultValue#{Js.truthy?(opt['ordinal']) ? "#{sep}ordinal#{sep}" : sep}other"]
      end
      count_default = opt["defaultValue#{default_suffix}"]
      count_default = opt["defaultValue#{ordinal_fallback_suffix}"] if count_default.nil?
      count_default = other_default if count_default.nil?
      default_value = needs_zero ? opt["defaultValue#{sep}zero"] : nil
      default_value = count_default if default_value.nil?

      res_for_obj = res
      res_for_obj = default_value if !Js.truthy?(res) && has_default
      object_hit = Js.truthy?(res_for_obj) && Js.object?(res_for_obj) && !(join_arrays.is_a?(String) && res_for_obj.is_a?(Array))
      object_not_returned = object_hit && !Js.truthy?(opt["returnObjects"]) && !Js.truthy?(@options["returnObjects"])
      handler = @options["returnedObjectHandler"]
      if object_not_returned && handler.respond_to?(:call)
        r = handler.call(res_used_key, res_for_obj, opt.merge("ns" => namespaces))
        return return_details ? details_from(resolved, r, opt) : r
      end
      @logger.warn("accessing an object - but returnObjects options is not enabled!") if object_not_returned

      if object_hit && !object_not_returned
        if Js.truthy?(key_separator)
          is_array = res_for_obj.is_a?(Array)
          copy = is_array ? [] : {}
          new_key = is_array ? res_exact_used_key : res_used_key
          Js.keys(res_for_obj).each do |m|
            deep_key = "#{new_key}#{key_separator}#{m}"
            sub_opt = opt.merge("joinArrays" => false, "ns" => namespaces)
            if has_default && !Js.truthy?(res)
              sub_opt["defaultValue"] = handle_as_object?(default_value) ? Js.get(default_value, m) : UNDEFINED
              sub_opt.delete("defaultValue") if Js.undefined?(sub_opt["defaultValue"])
            end
            value = translate(deep_key, sub_opt)
            value = Js.get(res_for_obj, m) if value == deep_key
            Js.set(copy, m, value)
          end
          res = copy
        end
      elsif join_arrays.is_a?(String) && res.is_a?(Array)
        res = res.map { |v| Js.nullish?(v) ? "" : Js.to_js_string(v) }.join(join_arrays)
        res = extend_translation(res, keys, opt, resolved, last_key) unless res.empty?
      else
        used_default = false
        used_key = false
        res = UNDEFINED if object_not_returned
        if !valid_lookup?(res) && has_default && !(object_not_returned && handle_as_object?(default_value))
          used_default = true
          res = default_value.nil? ? UNDEFINED : default_value
        end
        if !valid_lookup?(res) && !(used_default && res == "")
          used_key = true
          res = key
        end
        no_value_fallback = Js.truthy?(opt["missingKeyNoValueFallbackToKey"]) || Js.truthy?(@options["missingKeyNoValueFallbackToKey"])
        res_for_missing = no_value_fallback && used_key ? UNDEFINED : res
        update_missing = has_default && default_value != res && Js.truthy?(@options["updateMissing"])
        if !object_not_returned && (used_key || used_default || update_missing)
          missing_suffix = needs_plural && !update_missing ? plural_resolver.suffix(lng, opt["count"], opt) : ""
          @logger.log(update_missing ? "updateKey" : "missingKey", lng, namespace, "#{key}#{missing_suffix}", update_missing ? default_value : res)
          handle_missing(opt, lng, namespace, key, res, res_for_missing, default_value, count_default, other_default,
                         default_suffix, needs_plural, needs_zero, has_default, update_missing)
        end
        res = extend_translation(res, keys, opt, resolved, last_key)
        res = "#{namespace}#{ns_separator}#{key}" if used_key && res == key && Js.truthy?(@options["appendNamespaceToMissingKey"])
        parse_missing = @options["parseMissingKeyHandler"]
        if (used_key || used_default) && parse_missing.respond_to?(:call)
          shown_key = Js.truthy?(@options["appendNamespaceToMissingKey"]) ? "#{namespace}#{ns_separator}#{key}" : key
          res = parse_missing.call(shown_key, used_default ? res : nil, opt)
        end
      end
      return details_from(resolved, res, opt) if return_details

      res
    end

    def extend_translation(res, keys, opt, resolved, last_key)
      unless Js.truthy?(opt["skipInterpolation"])
        ip = interpolator
        if opt["interpolation"].is_a?(Hash)
          merged = @options.merge("interpolation" => (@options["interpolation"] || {}).merge(opt["interpolation"].transform_keys(&:to_s)))
          ip = interpolator.with_options(merged)
        end
        per_call_skip = opt["interpolation"].is_a?(Hash) ? Js.get(opt["interpolation"], "skipOnVariables") : UNDEFINED
        skip_on_variables = res.is_a?(String) &&
                            (Js.undefined?(per_call_skip) ? Js.truthy?(Js.get(@options["interpolation"] || {}, "skipOnVariables")) : per_call_skip)
        nest_before = 0
        nest_before = res.scan(ip.nesting_regexp).length if skip_on_variables && res.include?(ip.nesting_prefix_text)
        replace = opt["replace"]
        data = Js.truthy?(replace) && !replace.is_a?(String) ? replace : opt
        defaults = Js.get(@options["interpolation"] || {}, "defaultVariables")
        data = defaults.transform_keys(&:to_s).merge(data.is_a?(Hash) ? data.transform_keys(&:to_s) : {}) if defaults.is_a?(Hash)
        lng = first_truthy(opt["lng"], @language, resolved && resolved[:used_lng])
        res = ip.interpolate(res, data, lng, opt)
        if skip_on_variables && res.is_a?(String)
          nest_after = res.include?(ip.nesting_prefix_text) ? res.scan(ip.nesting_regexp).length : 0
          opt["nest"] = false if nest_before < nest_after
        end
        opt["lng"] = first_truthy(@language, resolved[:used_lng]) if !Js.truthy?(opt["lng"]) && resolved && Js.truthy?(resolved[:res])
        unless opt["nest"] == false
          res = ip.nest(res, lambda { |k, o|
            if last_key && last_key[0] == k && !Js.truthy?(opt["context"])
              @logger.warn("It seems you are nesting recursively key: #{k} in key: #{keys[0]}")
              next nil
            end
            nested_translate(k, o, keys)
          }, opt)
        end
      end
      post_process(res, keys, opt, resolved)
    end

    def resolve(keys, opt = {})
      found = UNDEFINED
      used_key = exact_used_key = used_lng = used_ns = nil
      keys = [keys] if keys.is_a?(String)
      sep = @options["pluralSeparator"]
      context_sep = Js.truthy?(@options["contextSeparator"]) ? @options["contextSeparator"] : "_"
      keys.each do |k|
        break if valid_lookup?(found)

        extracted = extract_from_key(k.to_s, opt)
        key = extracted[:key]
        used_key = key
        namespaces = extracted[:namespaces]
        namespaces = namespaces + Array(@options["fallbackNS"]) if Js.truthy?(@options["fallbackNS"])
        needs_plural = opt.key?("count") && !opt["count"].is_a?(String)
        needs_zero = needs_plural && !Js.truthy?(opt["ordinal"]) && zero?(opt["count"])
        context = opt["context"]
        needs_context = opt.key?("context") && (context.is_a?(String) || Js.number?(context)) && context != ""
        context_text = Js.make_string(context)
        codes = Js.truthy?(opt["lngs"]) ? opt["lngs"] : language_utils.to_resolve_hierarchy(Js.truthy?(opt["lng"]) ? opt["lng"] : @language, opt.key?("fallbackLng") ? opt["fallbackLng"] : UNDEFINED)
        namespaces.each do |ns|
          break if valid_lookup?(found)

          used_ns = ns
          codes.each do |code|
            break if valid_lookup?(found)

            used_lng = code
            final_keys = [key]
            plural_suffix = needs_plural ? plural_resolver.suffix(code, opt["count"], opt) : nil
            zero_suffix = "#{sep}zero"
            ordinal_prefix = "#{sep}ordinal#{sep}"
            if needs_plural
              final_keys << (key + plural_suffix.sub(ordinal_prefix, sep)) if Js.truthy?(opt["ordinal"]) && plural_suffix.start_with?(ordinal_prefix)
              final_keys << (key + plural_suffix)
              final_keys << (key + zero_suffix) if needs_zero
            end
            if needs_context
              context_key = "#{key}#{context_sep}#{context_text}"
              final_keys << context_key
              if needs_plural
                final_keys << (context_key + plural_suffix.sub(ordinal_prefix, sep)) if Js.truthy?(opt["ordinal"]) && plural_suffix.start_with?(ordinal_prefix)
                final_keys << (context_key + plural_suffix)
                final_keys << (context_key + zero_suffix) if needs_zero
              end
            end
            if needs_plural
              other_suffix = "#{Js.truthy?(opt['ordinal']) ? ordinal_prefix : sep}other"
              if plural_suffix != other_suffix
                final_keys.unshift("#{key}#{context_sep}#{context_text}#{other_suffix}") if needs_context
                final_keys.unshift(key + other_suffix)
              end
            end
            while (possible = final_keys.pop)
              break if possible.empty?
              next if valid_lookup?(found)

              exact_used_key = possible
              found = get_resource(code, ns, possible, opt)
            end
          end
        end
      end
      { res: found, used_key: used_key, exact_used_key: exact_used_key, used_lng: used_lng, used_ns: used_ns }
    end

    def valid_lookup?(res)
      !Js.undefined?(res) && !(!Js.truthy?(@options["returnNull"]) && res.nil?) &&
        !(!Js.truthy?(@options["returnEmptyString"]) && res == "")
    end

    def get_resource(code, ns, key, options = {})
      resource_store.get_resource(code, ns, key, options)
    end

    def used_params(options = {})
      replace = options["replace"]
      use_replace = Js.truthy?(replace) && !replace.is_a?(String)
      data = use_replace ? replace.transform_keys(&:to_s) : options
      data = data.merge("count" => options["count"]) if use_replace && options.key?("count")
      defaults = Js.get(@options["interpolation"] || {}, "defaultVariables")
      data = defaults.transform_keys(&:to_s).merge(data) if defaults.is_a?(Hash)
      data = data.reject { |k, _| NOT_OBJECT_KEYS.include?(k) } unless use_replace
      data
    end

    def self.default_value?(options)
      options.any? { |k, v| k.to_s.start_with?("defaultValue") && !Js.undefined?(v) }
    end

    private

    def nested_translate(key, options, keys)
      depth = (Thread.current[:i18next_nesting_depth] || 0) + 1
      raise NestingError, "nesting is more than #{MAX_NESTING_DEPTH} levels deep at key #{key}" if depth > MAX_NESTING_DEPTH

      Thread.current[:i18next_nesting_depth] = depth
      translate(key, options, keys)
    ensure
      Thread.current[:i18next_nesting_depth] = depth - 1 if depth && depth <= MAX_NESTING_DEPTH + 1
    end

    def resource_store = @services[:resource_store]
    def language_utils = @services[:language_utils]
    def plural_resolver = @services[:plural_resolver]
    def interpolator = @services[:interpolator]

    def first_truthy(*values) = values.find { |v| Js.truthy?(v) }

    def zero?(count) = Js.number?(count) && count.zero?

    # i18next's shouldHandleAsObject: anything but a string, boolean or number (null too).
    def handle_as_object?(res) = !res.is_a?(String) && res != true && res != false && !Js.number?(res)

    def details(res, used_key, exact_used_key, lng, ns, opt)
      Details.new(res: res, used_key: used_key, exact_used_key: exact_used_key, used_lng: lng, used_ns: ns,
                  used_params: used_params(opt))
    end

    def details_from(resolved, res, opt)
      Details.new(res: res, used_key: resolved[:used_key], exact_used_key: resolved[:exact_used_key],
                  used_lng: resolved[:used_lng], used_ns: resolved[:used_ns], used_params: used_params(opt))
    end

    def post_process(res, keys, opt, resolved)
      names = opt.key?("postProcess") && Js.truthy?(opt["postProcess"]) ? opt["postProcess"] : @options["postProcess"]
      names = [names] if names.is_a?(String)
      return res if res.nil? || Js.undefined?(res) || !names.is_a?(Array) || names.empty? || opt["applyPostProcessor"] == false

      pp_options = opt
      if Js.truthy?(@options["postProcessPassResolved"])
        pp_options = { "i18nResolved" => resolved.merge(used_params: used_params(opt)) }.merge(opt)
      end
      names.each do |name|
        processor = @services[:post_processors][name.to_s]
        unless processor
          @logger.once("postProcess:#{name}", :warn, "postProcess: '#{name}' is not registered on this i18next instance")
          next
        end
        out = processor.call(res, keys, pp_options, self)
        res = out unless out.nil?
      end
      res
    end

    def handle_missing(opt, lng, namespace, key, res, res_for_missing, default_value, count_default, other_default,
                       default_suffix, needs_plural, needs_zero, has_default, update_missing)
      return unless Js.truthy?(@options["saveMissing"])

      sep = @options["pluralSeparator"]
      lngs = []
      fallback_lngs = language_utils.fallback_codes(@options["fallbackLng"], Js.truthy?(opt["lng"]) ? opt["lng"] : @language)
      if @options["saveMissingTo"] == "fallback" && fallback_lngs && Js.truthy?(fallback_lngs[0])
        lngs.concat(fallback_lngs)
      elsif @options["saveMissingTo"] == "all"
        lngs = language_utils.to_resolve_hierarchy(Js.truthy?(opt["lng"]) ? opt["lng"] : @language)
      else
        lngs << (Js.truthy?(opt["lng"]) ? opt["lng"] : @language)
      end
      deliver = lambda do |l, k, specific_default|
        default_for_missing = has_default && specific_default != res ? specific_default : res_for_missing
        default_for_missing = nil if Js.undefined?(default_for_missing)
        handler = @options["missingKeyHandler"]
        if handler.respond_to?(:call)
          handler.call(l, namespace, k, default_for_missing, update_missing, opt)
        elsif l.is_a?(Array) && Js.truthy?(l[0]) && !k.to_s.empty? && @services[:has_loaded_namespace]&.call(namespace)
          resource_store.add_resource(l[0].to_s, namespace.to_s, k.to_s, default_for_missing)
        end
        emit("missingKey", l, namespace, k, res)
      end
      if Js.truthy?(@options["saveMissingPlurals"]) && needs_plural
        lngs.each do |language|
          suffixes = plural_resolver.suffixes(language, opt)
          zero_default = opt["defaultValue#{sep}zero"]
          suffixes << "#{sep}zero" if needs_zero && !zero_default.nil? && !suffixes.include?("#{sep}zero")
          suffixes.each do |suffix|
            value = opt["defaultValue#{suffix}"]
            value = (suffix == default_suffix ? count_default : other_default) if value.nil?
            value = default_value if value.nil?
            deliver.call([language], key + suffix, value)
          end
        end
      else
        deliver.call(lngs, key, default_value)
      end
    end
  end
end
