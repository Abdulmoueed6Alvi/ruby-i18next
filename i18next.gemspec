# frozen_string_literal: true

require_relative "lib/i18next/version"

Gem::Specification.new do |spec|
  spec.name = "i18next"
  spec.version = I18next::VERSION
  spec.authors = ["Abdul Moueed Alvi"]
  spec.summary = "i18next for Ruby: read the same i18next JSON translations as your React, Vue or Svelte frontend."
  spec.description = "A Ruby port of i18next 27. Use your frontend's i18next JSON files in Rails, Sinatra or any Ruby " \
                     "backend with the same keys, namespaces, plurals (CLDR rules, as Intl.PluralRules picks them), " \
                     "context, interpolation, $t() nesting, fallback languages and returnObjects. Checked against " \
                     "i18next itself on tens of thousands of calls."
  spec.homepage = "https://github.com/Abdulmoueed6Alvi/ruby-i18next"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb"] + Dir["lib/i18next/data/*.json"] + %w[README.md LICENSE NOTICE CHANGELOG.md]
  spec.require_paths = ["lib"]
end
