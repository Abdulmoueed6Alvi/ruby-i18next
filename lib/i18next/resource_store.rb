# frozen_string_literal: true

module I18next
  # Holds the translations: data[lng][ns] = nested hash of strings.
  class ResourceStore
    include EventEmitter

    attr_accessor :data, :options

    def initialize(data, options)
      super()
      @data = data || {}
      @options = options
      @options["keySeparator"] = "." unless @options.key?("keySeparator")
      @options["ignoreJSONStructure"] = true unless @options.key?("ignoreJSONStructure")
    end

    def add_namespaces(ns)
      @options["ns"] << ns unless @options["ns"].include?(ns)
    end

    def remove_namespaces(ns)
      @options["ns"].delete(ns)
    end

    def get_resource(lng, ns, key = nil, options = {})
      key_separator = options.key?("keySeparator") ? options["keySeparator"] : @options["keySeparator"]
      ignore_json = options.key?("ignoreJSONStructure") ? options["ignoreJSONStructure"] : @options["ignoreJSONStructure"]
      path = [lng.to_s, ns.to_s]
      if Js.truthy?(key)
        if key.is_a?(Array)
          path.concat(key.map(&:to_s))
        elsif key.is_a?(String) && Js.truthy?(key_separator)
          path.concat(key.split(key_separator, -1).then { |p| p.empty? ? [""] : p })
        else
          path << key.to_s
        end
      end
      result = Utils.get_path(@data, path)
      return result if !Js.nullish?(result) || !ignore_json || !key.is_a?(String)

      bundle = Js.get(Js.get(@data, lng.to_s), ns.to_s)
      Utils.deep_find(Js.undefined?(bundle) ? nil : bundle, key, key_separator)
    end

    def add_resource(lng, ns, key, value, options = { "silent" => false })
      assert_separate("addResource", lng, ns, key)
      key_separator = options.key?("keySeparator") ? options["keySeparator"] : @options["keySeparator"]
      path = [lng, ns]
      path.concat(Js.truthy?(key_separator) ? key.split(key_separator, -1) : [key]) if Js.truthy?(key)
      add_namespaces(ns)
      Utils.set_path(@data, path, value)
      emit("added", lng, ns, key, value) unless options["silent"]
    end

    def add_resources(lng, ns, resources, options = { "silent" => false })
      assert_separate("addResources", lng, ns)
      (resources || {}).each do |k, v|
        next if %w[__proto__ constructor].include?(k.to_s)

        add_resource(lng, ns, k.to_s, Utils.deep_stringify(v), { "silent" => true })
      end
      emit("added", lng, ns, resources) unless options["silent"]
    end

    def add_resource_bundle(lng, ns, resources, deep = false, overwrite = false, options = {})
      assert_separate("addResourceBundle", lng, ns)
      path = [lng, ns]
      add_namespaces(ns)
      pack = Utils.get_path(@data, path)
      pack = {} unless Js.truthy?(pack)
      resources = Utils.deep_stringify(resources || {})
      if deep
        Utils.deep_extend(pack, resources, overwrite)
      else
        pack = pack.merge(resources)
      end
      Utils.set_path(@data, path, pack)
      emit("added", lng, ns, resources) unless options["silent"]
    end

    def remove_resource_bundle(lng, ns)
      @data[lng]&.delete(ns) if resource_bundle?(lng, ns)
      remove_namespaces(ns)
      emit("removed", lng, ns)
    end

    def resource_bundle?(lng, ns) = !Js.undefined?(get_resource(lng, ns))

    def get_resource_bundle(lng, ns = nil)
      ns ||= @options["defaultNS"]
      ns = ns.first if ns.is_a?(Array)
      get_resource(lng, ns)
    end

    def get_data_by_language(lng) = Js.get(@data, lng.to_s).then { |v| Js.undefined?(v) ? nil : v }

    def language_has_translations?(lng)
      data = get_data_by_language(lng.to_s) if lng
      return false unless data.is_a?(Hash)

      data.each_value.any? { |bundle| Js.truthy?(bundle) && !(bundle.respond_to?(:empty?) && bundle.empty?) }
    end

    def to_h = @data

    private

    def assert_separate(method, *args)
      return if args.all? { |a| a.is_a?(String) }

      raise TypeError, "#{method}: pass language, namespace#{method == 'addResource' ? ' and key' : ''} as separate strings"
    end
  end
end
