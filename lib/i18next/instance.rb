# frozen_string_literal: true

require "json"

module I18next
  # One i18next instance: options, translations, the current language and t().
  #
  #   i18n = I18next::Instance.new(lng: "de", fallback_lng: "en", resources: {...})
  #   i18n.t("welcome", name: "Ada")
  class Instance
    include EventEmitter

    RTL_LANGUAGES = %w[
      ar shu sqr ssh xaa yhd yud aao abh abv acm acq acw acx acy adf ads aeb aec afb ajp apc apd arb arq ars ary
      arz auz avl ayh ayl ayn ayp bbz pga he iw ps pbt pbu pst prp prd ug ur ydd yds yih ji yi hbo men xmn fa jpr
      peo pes prs dv sam ckb
    ].freeze

    def self.defaults
      {
        "debug" => false,
        "ns" => ["translation"],
        "defaultNS" => ["translation"],
        "fallbackLng" => false,
        "fallbackNS" => false,
        "supportedLngs" => false,
        "nonExplicitSupportedLngs" => false,
        "load" => "all",
        "preload" => false,
        "keySeparator" => ".",
        "nsSeparator" => ":",
        "pluralSeparator" => "_",
        "contextSeparator" => "_",
        "partialBundledLanguages" => false,
        "saveMissing" => false,
        "updateMissing" => false,
        "saveMissingTo" => "fallback",
        "saveMissingPlurals" => true,
        "missingKeyHandler" => false,
        "missingInterpolationHandler" => false,
        "postProcess" => false,
        "postProcessPassResolved" => false,
        "returnNull" => false,
        "returnEmptyString" => false,
        "returnObjects" => false,
        "joinArrays" => false,
        "returnedObjectHandler" => false,
        "parseMissingKeyHandler" => false,
        "appendNamespaceToMissingKey" => false,
        "appendNamespaceToCIMode" => false,
        "interpolation" => {
          "escapeValue" => true,
          "prefix" => "{{",
          "suffix" => "}}",
          "formatSeparator" => ",",
          "unescapePrefix" => "-",
          "nestingPrefix" => "$t(",
          "nestingSuffix" => ")",
          "nestingOptionsSeparator" => ",",
          "maxReplaces" => 1000,
          "skipOnVariables" => true
        }
      }
    end

    attr_reader :options, :language, :languages, :resolved_language, :store, :services, :translator, :logger,
                :formatter

    # Same as I18next::Instance.new.init(options).
    def initialize(options = nil, **kwargs)
      super()
      @options = self.class.defaults
      @user_options = {}
      @post_processors = {}
      @services = { post_processors: @post_processors }
      init(options, **kwargs) if options || !kwargs.empty?
    end

    def init(options = nil, **kwargs)
      options = Options.init((options || {}).merge(kwargs))
      options["resources"] = Utils.deep_stringify(options["resources"]) if options["resources"]
      if options["defaultNS"].nil? && options["ns"]
        if options["ns"].is_a?(String)
          options["defaultNS"] = options["ns"]
        elsif !options["ns"].include?("translation")
          options["defaultNS"] = options["ns"][0]
        end
      end
      transform_options(options)
      @user_options = @user_options.merge(options)
      merged = @options.merge(options)
      merged["interpolation"] = self.class.defaults["interpolation"].merge(@options["interpolation"] || {}).merge(options["interpolation"] || {})
      @options = merged
      @options["userDefinedKeySeparator"] = @user_options["keySeparator"] if @user_options.key?("keySeparator")
      @options["userDefinedNsSeparator"] = @user_options["nsSeparator"] if @user_options.key?("nsSeparator")
      @configured_lngs = (@configured_lngs || []) | configured_codes(@user_options)

      @logger = Logger.new(@options["logger"], debug: Js.truthy?(@options["debug"]))
      lu = LanguageUtils.new(@options, @logger)
      @store = ResourceStore.new(@options["resources"], @options)
      @formatter = Formatter.new(@logger, @options)
      @services[:logger] = @logger
      @services[:resource_store] = @store
      @services[:language_utils] = lu
      @services[:plural_resolver] = PluralResolver.new(lu, { "prepend" => @options["pluralSeparator"] }, @logger)
      @services[:formatter] = @formatter
      @services[:has_loaded_namespace] = ->(ns) { loaded_namespace?(ns) }
      interpolator = Interpolator.new(@options, @logger)
      formatter = @formatter
      interpolator.format_fn = ->(value, format, lng, opts) { formatter.format(value, format, lng, opts) }
      @services[:interpolator] = interpolator
      @translator = Translator.new(@services, @options)
      @translator.on("*") { |event, *args| emit(event, *args) }
      @store.on("*") { |event, *args| emit(event, *args) }

      if Js.truthy?(@options["fallbackLng"]) && !Js.truthy?(@options["lng"])
        codes = lu.fallback_codes(@options["fallbackLng"])
        @options["lng"] = codes[0] if !codes.empty? && codes[0] != "dev"
      end
      @logger.warn("init: no lng is defined") unless Js.truthy?(@options["lng"])
      @initialized = true
      change_language(@options["lng"])
      emit("initialized", @options)
      self
    end

    def initialized? = !!@initialized

    # Translates a key. Options can be snake_case or camelCase; anything else is
    # interpolation data. A String second argument is the default value.
    def t(keys, options = nil, *rest, **kwargs)
      opt = overload_options(options, rest).merge(kwargs)
      @translator.translate(normalize_keys(keys), Options.translate(opt))
    end
    alias translate t

    def exists?(key, options = nil, **kwargs)
      opt = Options.translate((options || {}).merge(kwargs))
      opt["interpolation"] ||= {}
      @translator.exists?(normalize_keys(key), opt)
    end
    alias exists exists?

    def change_language(lng = nil)
      lng = lng.to_s if lng.is_a?(Symbol)
      lngs = lng
      supported = @options["supportedLngs"]
      if lngs && !supported
        list = Array(lngs).reject { |c| refused_code?(c) }
        lngs = list if list.length < Array(lngs).length
      end
      first = lngs.is_a?(String) ? lngs : (lngs.is_a?(Array) ? lngs[0] : nil)
      lu = @services[:language_utils]
      l = @store.language_has_translations?(first) ? first : lu.best_match_from_codes(lngs.is_a?(String) ? [lngs] : lngs)
      l = lu.best_match_from_codes([]) if supported && refused_code?(l)
      if Js.truthy?(l)
        @language = l
        @languages = lu.to_resolve_hierarchy(l)
        @resolved_language = nil
        set_resolved_language(l)
        @translator.change_language(l)
        emit("languageChanged", l)
        @logger.log("languageChanged", l)
      end
      self
    end

    # A translate function bound to a language, namespace and/or key prefix:
    #   t = i18n.fixed_t("de", "common", "buttons"); t.("save")
    def fixed_t(lng = nil, ns = nil, key_prefix = nil)
      FixedT.new(self, lng, ns, key_prefix)
    end
    alias get_fixed_t fixed_t

    def add_resource(lng, ns, key, value, options = {})
      @store.add_resource(lng.to_s, ns.to_s, key.to_s, Utils.deep_stringify(value), { "silent" => false }.merge(Options.init(options)))
      self
    end

    def add_resources(lng, ns, resources)
      @store.add_resources(lng.to_s, ns.to_s, resources)
      self
    end

    def add_resource_bundle(lng, ns, resources, deep = false, overwrite = false)
      @store.add_resource_bundle(lng.to_s, ns.to_s, resources, deep, overwrite)
      self
    end

    def remove_resource_bundle(lng, ns)
      @store.remove_resource_bundle(lng.to_s, ns.to_s)
      self
    end

    def get_resource(lng, ns, key, options = {})
      v = @store.get_resource(lng.to_s, ns.to_s, key.to_s, Options.init(options))
      Js.undefined?(v) ? nil : v
    end

    def resource_bundle?(lng, ns) = @store.resource_bundle?(lng.to_s, ns.to_s)
    alias has_resource_bundle resource_bundle?

    def get_resource_bundle(lng, ns = nil)
      v = @store.get_resource_bundle(lng.to_s, ns&.to_s)
      Js.undefined?(v) ? nil : v
    end

    def get_data_by_language(lng) = @store.get_data_by_language(lng.to_s)

    # Adds bundles from files laid out as <dir>/<lng>/<ns>.json (the i18next-http-backend
    # layout, e.g. public/locales). Returns the instance.
    def load_directory(dir, pattern: "{{lng}}/{{ns}}.json")
      I18next.read_directory(dir, pattern: pattern).each do |lng, namespaces|
        namespaces.each { |ns, data| add_resource_bundle(lng, ns, data, true, true) }
      end
      self
    end

    def load_namespaces(*ns)
      ns.flatten.map(&:to_s).each { |n| @options["ns"] << n unless @options["ns"].include?(n) }
      self
    end

    def set_default_namespace(ns)
      @options["defaultNS"] = ns
      @translator.options["defaultNS"] = ns
      self
    end
    alias default_namespace= set_default_namespace

    def loaded_namespace?(ns, options = {})
      return false unless @initialized
      return false if @languages.nil? || @languages.empty?

      true.tap { ns }
    end
    alias has_loaded_namespace loaded_namespace?

    # "rtl" or "ltr" for a language (defaults to the current one).
    def dir(lng = nil)
      lng ||= @resolved_language || (@languages && !@languages.empty? ? @languages[0] : @language)
      return "ltr" unless Js.truthy?(lng)

      lu = @services[:language_utils] || LanguageUtils.new(self.class.defaults, Logger.new)
      down = lng.downcase
      return "ltr" if (down.index("-latn") || -1) > 1

      RTL_LANGUAGES.include?(lu.language_part_from_code(lng).to_s.downcase) || (down.index("-arab") || -1) > 1 ? "rtl" : "ltr"
    end

    # Registers a format for "{{value, name}}". The block gets (value, lng, options).
    def add_formatter(name, callable = nil, &block)
      @formatter.add(name, callable || block)
      self
    end

    # Registers a cached format: the block gets (lng, options) and returns a callable for one value.
    def add_cached_formatter(name, callable = nil, &block)
      @formatter.add_cached(name, callable || block)
      self
    end

    # Registers a post-processor used with post_process: "name". The block gets
    # (value, key, options, translator) and returns the new value (or nil to keep it).
    def add_post_processor(name, callable = nil, &block)
      @post_processors[name.to_s] = callable || block
      self
    end

    # A post-processor object with #name and #process(value, key, options, translator).
    def use(mod)
      raise ArgumentError, "use: pass an object with #name and #process" unless mod.respond_to?(:name) && mod.respond_to?(:process)

      add_post_processor(mod.name) { |*args| mod.process(*args) }
    end

    # A new instance with these options and the same translations.
    def clone_instance(options = {}, fork_resource_store: false, **kwargs)
      opts = Options.init(options.merge(kwargs))
      fork = opts.delete("forkResourceStore") || fork_resource_store
      data = fork ? Marshal.load(Marshal.dump(@store.data)) : @store.data
      copy = self.class.new
      base = @user_options.reject { |k, _| k == "resources" }
      copy.init(base.merge(opts).merge("resources" => {}))
      copy.store.data = data
      copy.instance_variable_set(:@post_processors, @post_processors.dup)
      copy.services[:post_processors] = copy.instance_variable_get(:@post_processors)
      @formatter.formats.each { |k, v| copy.formatter.formats[k] = v }
      copy.change_language(opts["lng"] || @language)
      copy
    end

    def to_h
      { "options" => @options, "store" => @store.data, "language" => @language, "languages" => @languages,
        "resolvedLanguage" => @resolved_language }
    end

    private

    def transform_options(options)
      options["ns"] = [options["ns"]] if options["ns"].is_a?(String)
      options["fallbackLng"] = [options["fallbackLng"]] if options["fallbackLng"].is_a?(String)
      options["fallbackNS"] = [options["fallbackNS"]] if options["fallbackNS"].is_a?(String)
      if options["supportedLngs"].is_a?(Array) && !options["supportedLngs"].include?("cimode")
        options["supportedLngs"] = options["supportedLngs"] + ["cimode"]
      end
      options
    end

    def configured_codes(options)
      codes = Array(options["supportedLngs"] || []) + Array(options["preload"] || [])
      codes.concat((options["resources"] || {}).keys)
      fb = options["fallbackLng"]
      if fb.is_a?(String) || fb.is_a?(Array)
        codes.concat(Array(fb))
      elsif fb.is_a?(Hash)
        fb.each do |code, list|
          codes << code.to_s unless code.to_s == "default"
          codes.concat(Array(list))
        end
      end
      codes.map(&:to_s)
    end

    def refused_code?(code)
      return false if !code.is_a?(String) || Utils.safe_language_code?(code) || @configured_lngs.include?(code)

      @logger.once("lng:#{code}", :warn, "refused the language code '#{code[0, 64]}'")
      true
    end

    def set_resolved_language(lng)
      return if !Js.truthy?(lng) || !@languages || %w[cimode dev].include?(lng)

      @languages.each do |l|
        next if %w[cimode dev].include?(l)

        if @store.language_has_translations?(l)
          @resolved_language = l
          break
        end
      end
      return unless !@resolved_language && !@languages.include?(lng) && @store.language_has_translations?(lng)

      @resolved_language = lng
      @languages.unshift(lng)
    end

    def overload_options(options, rest)
      case options
      when Hash then options.dup
      when nil then rest.find { |r| r.is_a?(Hash) }&.dup || {}
      else
        ret = { "defaultValue" => options.to_s }
        ret["tDescription"] = rest[0] if rest[0].is_a?(String)
        extra = rest.find { |r| r.is_a?(Hash) }
        extra ? ret.merge(extra) : ret
      end
    end

    def normalize_keys(keys)
      case keys
      when Array then keys.map { |k| k.is_a?(Symbol) ? k.to_s : k }
      when Symbol then keys.to_s
      else keys
      end
    end
  end

  # What Instance#fixed_t returns: call it like t (t.("key") or t.call / t.t).
  class FixedT
    attr_reader :lng, :lngs, :ns, :key_prefix

    def initialize(instance, lng, ns, key_prefix)
      @instance = instance
      if lng.is_a?(String) || lng.is_a?(Symbol)
        @lng = lng.to_s
      else
        @lngs = lng
      end
      @ns = ns
      @key_prefix = key_prefix
    end

    def call(key, options = nil, *rest, **kwargs)
      opt = Options.translate(instance_overload(options, rest).merge(kwargs))
      # Like i18next, these keys are always set (nil when there is no value).
      opt["lng"] = @lng unless Js.truthy?(opt["lng"])
      opt["lngs"] = @lngs unless Js.truthy?(opt["lngs"])
      opt["ns"] = @ns unless Js.truthy?(opt["ns"])
      if opt["keyPrefix"] != ""
        opt["keyPrefix"] = [opt["keyPrefix"], @key_prefix].find { |v| Js.truthy?(v) } || @key_prefix
      end
      prefix = opt["keyPrefix"]
      separator = Js.truthy?(@instance.options["keySeparator"]) ? @instance.options["keySeparator"] : "."
      result_key =
        if Js.truthy?(prefix) && key.is_a?(Array)
          key.map { |k| "#{prefix}#{separator}#{k}" }
        else
          Js.truthy?(prefix) ? "#{prefix}#{separator}#{key}" : key
        end
      @instance.t(result_key, opt)
    end
    alias t call
    alias [] call

    def to_proc = method(:call).to_proc

    private

    def instance_overload(options, rest)
      @instance.send(:overload_options, options, rest)
    end
  end
end
