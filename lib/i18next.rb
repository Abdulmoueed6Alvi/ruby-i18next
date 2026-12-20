# frozen_string_literal: true

require "json"
require_relative "i18next/version"
require_relative "i18next/js"
require_relative "i18next/utils"
require_relative "i18next/event_emitter"
require_relative "i18next/logger"
require_relative "i18next/locale"
require_relative "i18next/plural_rules"
require_relative "i18next/options"
require_relative "i18next/resource_store"
require_relative "i18next/language_utils"
require_relative "i18next/plural_resolver"
require_relative "i18next/formatter"
require_relative "i18next/interpolator"
require_relative "i18next/translator"
require_relative "i18next/instance"

# A Ruby port of i18next (https://www.i18next.com): the same JSON translation files,
# keys, plurals, context, interpolation and nesting as the JavaScript library, so a Ruby
# backend can share translations with a React, Vue or Svelte frontend.
module I18next
  class << self
    # I18next.new(...) is I18next::Instance.new(...).
    def new(options = nil, **kwargs) = Instance.new(options, **kwargs)
    alias create_instance new

    # Reads translation files laid out as <dir>/<lng>/<ns>.json into a resources hash.
    # pattern can also be "{{lng}}.json" (one namespace, "translation") or
    # "{{ns}}/{{lng}}.json".
    def read_directory(dir, pattern: "{{lng}}/{{ns}}.json")
      regexp = Regexp.new("\\A#{Regexp.escape(pattern).gsub('\\{\\{lng\\}\\}', '(?<lng>[^/]+)').gsub('\\{\\{ns\\}\\}', '(?<ns>[^/]+)')}\\z")
      resources = {}
      Dir.glob(File.join(dir, "**", "*")).sort.each do |path|
        next unless File.file?(path)

        rel = path.delete_prefix(File.join(dir, ""))
        m = regexp.match(rel) or next
        ns = m.names.include?("ns") ? m[:ns] : "translation"
        (resources[m[:lng]] ||= {})[ns] = JSON.parse(File.read(path, encoding: "UTF-8"))
      end
      resources
    end
  end
end
