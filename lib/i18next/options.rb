# frozen_string_literal: true

module I18next
  # Turns Ruby-style options (symbols, snake_case) into the camelCase string keys i18next uses.
  module Options
    module_function

    INIT_KEYS = %w[
      lng fallbackLng fallbackNS defaultNS ns supportedLngs nonExplicitSupportedLngs load preload lowerCaseLng
      cleanCode keySeparator nsSeparator pluralSeparator contextSeparator saveMissing updateMissing saveMissingTo
      saveMissingPlurals missingKeyHandler missingInterpolationHandler postProcess postProcessPassResolved
      returnNull returnEmptyString returnObjects returnDetails joinArrays returnedObjectHandler
      parseMissingKeyHandler appendNamespaceToMissingKey appendNamespaceToCIMode ignoreJSONStructure
      missingKeyNoValueFallbackToKey interpolation resources debug logger partialBundledLanguages
    ].freeze

    T_KEYS = %w[
      defaultValue count context replace lng lngs fallbackLng ns keySeparator nsSeparator returnObjects
      returnDetails joinArrays postProcess interpolation skipInterpolation ordinal keyPrefix nest
      missingInterpolationHandler applyPostProcessor appendNamespaceToCIMode missingKeyNoValueFallbackToKey
      ignoreJSONStructure formatParams tDescription
    ].freeze

    INTERPOLATION_KEYS = %w[
      escape escapeValue useRawValueToEscape prefix suffix formatSeparator unescapePrefix unescapeSuffix
      nestingPrefix nestingSuffix nestingOptionsSeparator maxReplaces skipOnVariables alwaysFormat defaultVariables
    ].freeze

    def lookup_table(keys)
      keys.each_with_object({}) do |k, h|
        h[k] = k
        h[underscore(k)] = k
      end
    end

    def underscore(name)
      name.gsub("JSON", "Json").gsub("CIMode", "Cimode").gsub("NS", "Ns").gsub(/([A-Z])/) { "_#{Regexp.last_match(1).downcase}" }
    end

    INIT_TABLE = lookup_table(INIT_KEYS).freeze
    T_TABLE = lookup_table(T_KEYS).freeze
    INTERPOLATION_TABLE = lookup_table(INTERPOLATION_KEYS).freeze

    # Init options: every known key may be written in snake_case.
    def init(hash)
      out = {}
      (hash || {}).each do |k, v|
        key = k.to_s
        key = INIT_TABLE.fetch(key, key)
        out[key] = key == "interpolation" ? interpolation(v) : v
      end
      out
    end

    def interpolation(hash)
      return hash unless hash.is_a?(Hash)

      hash.each_with_object({}) { |(k, v), out| out[INTERPOLATION_TABLE.fetch(k.to_s, k.to_s)] = v }
    end

    # t() options: known option names may be snake_case; everything else is interpolation
    # data and keeps its name. default_value_one -> defaultValue_one.
    def translate(hash)
      out = {}
      (hash || {}).each do |k, v|
        key = k.to_s
        key = if T_TABLE.key?(key) then T_TABLE[key]
              elsif key.start_with?("default_value") then "defaultValue#{key.delete_prefix('default_value')}"
              else key
              end
        out[key] = key == "interpolation" ? interpolation(v) : v
      end
      out
    end
  end
end
