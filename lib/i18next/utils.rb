# frozen_string_literal: true

module I18next
  # Ports of the helpers at the top of i18next's source (getPath, deepFind, ...).
  module Utils
    module_function

    ENTITY_MAP = { "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;", "'" => "&#39;" }.freeze
    LOOKS_LIKE_PATH_CHARS = [" ", ",", "?", "!", ";"].freeze
    MAX_JOINED_SEGMENTS = 100
    SAFE_LANGUAGE_CODE = /\A[A-Za-z0-9_@.-]{1,128}\z/.freeze

    def clean_key(key)
      key.is_a?(String) && key.include?("###") ? key.gsub("###", ".") : key
    end

    def cannot_traverse_deeper?(object) = !Js.object?(object)

    def split_path(path)
      return path unless path.is_a?(String)

      path.empty? ? [""] : path.split(".", -1)
    end

    # Returns [obj, key]; obj is UNDEFINED when the path runs into a leaf.
    def last_of_path(object, path, create: false)
      stack = split_path(path)
      index = 0
      while index < stack.length - 1
        return [UNDEFINED, nil] if cannot_traverse_deeper?(object)

        key = clean_key(stack[index]).to_s
        Js.set(object, key, {}) if create && !Js.truthy?(Js.get(object, key)) && object.is_a?(Hash)
        value = Js.get(object, key)
        object = Js.undefined?(value) ? {} : value
        index += 1
      end
      return [UNDEFINED, nil] if cannot_traverse_deeper?(object)

      [object, clean_key(stack[index]).to_s]
    end

    def set_path(object, path, new_value)
      obj, key = last_of_path(object, path, create: true)
      if (!Js.undefined?(obj) && !(obj.is_a?(Array) && key == "length")) || path.length == 1
        Js.set(obj, key, new_value) unless Js.undefined?(obj)
        return
      end

      last_key = path[-1]
      prefix = path[0...-1]
      last_obj, last_k = last_of_path(object, prefix, create: true)
      while Js.undefined?(last_obj) && !prefix.empty?
        last_key = "#{prefix[-1]}.#{last_key}"
        prefix = prefix[0...-1]
        last_obj, last_k = last_of_path(object, prefix, create: true)
        last_obj = UNDEFINED if Js.object?(last_obj) && !Js.undefined?(Js.get(last_obj, "#{last_k}.#{last_key}"))
      end
      Js.set(last_obj, "#{last_k}.#{last_key}", new_value) unless Js.undefined?(last_obj)
    end

    def get_path(object, path)
      obj, key = last_of_path(object, path)
      return UNDEFINED if Js.undefined?(obj)

      Js.get(obj, key)
    end

    def get_path_with_defaults(data, default_data, key)
      value = get_path(data, key)
      return value unless Js.undefined?(value)

      get_path(default_data, key)
    end

    def leaf?(value) = !Js.object?(value)

    def deep_extend(target, source, overwrite)
      Js.keys(source).each do |prop|
        next if %w[__proto__ constructor].include?(prop)

        source_value = Js.get(source, prop)
        if Js.own?(target, prop)
          target_value = Js.get(target, prop)
          if leaf?(target_value) || leaf?(source_value)
            Js.set(target, prop, source_value) if overwrite
          else
            deep_extend(target_value, source_value, overwrite)
          end
        else
          Js.set(target, prop, source_value)
        end
      end
      target
    end

    def regex_escape(str) = str.gsub(%r{[\-\[\]/{}()*+?.\\^$|]}) { |c| "\\#{c}" }

    def escape(data)
      return data unless data.is_a?(String)

      data.gsub(/[&<>"']/, ENTITY_MAP)
    end

    def looks_like_object_path?(key, ns_separator, key_separator)
      ns_separator = ns_separator.is_a?(String) ? ns_separator : ""
      key_separator = key_separator.is_a?(String) ? key_separator : ""
      possible = LOOKS_LIKE_PATH_CHARS.reject { |c| ns_separator.include?(c) || key_separator.include?(c) }
      return true if possible.empty?

      regexp = Regexp.union(possible)
      matched = !regexp.match?(key)
      unless matched
        ki = key_separator.empty? ? 0 : key.index(key_separator)
        matched = true if ki&.positive? && !regexp.match?(key[0, ki])
      end
      matched
    end

    def deep_find(obj, path, key_separator = ".")
      return UNDEFINED unless Js.truthy?(obj)

      direct = Js.get(obj, path)
      return direct if Js.truthy?(direct)
      return Js.get(obj, path) unless key_separator.is_a?(String) && !key_separator.empty?

      tokens = path.split(key_separator, -1)
      tokens = [""] if tokens.empty?
      return Js.get(obj, path) if tokens.length > MAX_JOINED_SEGMENTS

      current = obj
      i = 0
      while i < tokens.length
        return UNDEFINED unless Js.object?(current)

        nxt = UNDEFINED
        next_path = +""
        j = i
        while j < tokens.length
          next_path << key_separator if j != i
          next_path << tokens[j]
          nxt = Js.get(current, next_path)
          unless Js.undefined?(nxt)
            if (nxt.is_a?(String) || Js.number?(nxt) || nxt == true || nxt == false) && j < tokens.length - 1
              j += 1
              next
            end
            i += j - i + 1
            break
          end
          j += 1
        end
        current = nxt
        break if j >= tokens.length && Js.undefined?(nxt)
      end
      current
    end

    def cleaned_code(code) = code.is_a?(String) ? code.tr("_", "-") : code

    def space?(char) = [" ", "\t", "\n", "\r"].include?(char)

    def unclosed_paren?(str)
      depth = 0
      quoted = false
      prev = ""
      i = 0
      while i < str.length
        c = str[i]
        if quoted
          if c == "'"
            j = i + 1
            j += 1 while j < str.length && space?(str[j])
            if [")", ";"].include?(str[j])
              quoted = false
              prev = c
            end
          end
        elsif c == "'" && ["(", ":", ";"].include?(prev)
          quoted = true
        else
          if c == "("
            depth += 1
          elsif c == ")" && depth.positive?
            depth -= 1
          end
          prev = c unless space?(c)
        end
        i += 1
      end
      depth.positive?
    end

    def split_formats(str, separator)
      raw = str.split(separator, -1)
      raw = [""] if raw.empty?
      formats = []
      i = 0
      while i < raw.length
        f = raw[i]
        while unclosed_paren?(f) && i + 1 < raw.length
          i += 1
          f = "#{f}#{separator}#{raw[i]}"
        end
        formats << f
        i += 1
      end
      formats
    end

    def safe_language_code?(code)
      code.is_a?(String) && SAFE_LANGUAGE_CODE.match?(code) && !code.include?("..") &&
        !%w[__proto__ constructor prototype].include?(code)
    end

    # A deep copy with string keys, like JSON.parse(JSON.stringify(data)) for plain data.
    def deep_stringify(value)
      case value
      when Hash then value.each_with_object({}) { |(k, v), out| out[k.to_s] = deep_stringify(v) }
      when Array then value.map { |v| deep_stringify(v) }
      when Symbol then value.to_s
      else value
      end
    end
  end
end
