# frozen_string_literal: true

require "bundler/gem_tasks"
require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.test_files = FileList["test/*_test.rb"]
  t.warning = true
end

desc "Regenerate lib/i18next/data/plurals.json from CLDR and Node's Intl (needs npm install in test/js)"
task :plural_data do
  sh "node script/generate_plural_data.mjs"
end

task default: :test
