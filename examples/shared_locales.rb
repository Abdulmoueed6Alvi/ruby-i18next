# frozen_string_literal: true

# The same locales/<lng>/translation.json files a React app loads with i18next,
# read on the Ruby side (for example in a Rails mailer or a background job).
#
#   ruby -Ilib examples/shared_locales.rb
require "i18next"

i18n = I18next.new(lng: "en", fallback_lng: "en")
i18n.load_directory(File.join(__dir__, "locales"))

puts i18n.t("welcome", name: "Ada")
puts i18n.t("cart.items", count: 0)
puts i18n.t("cart.items", count: 3)
puts i18n.t("order.shipped", id: 1042, context: "express")
puts i18n.t("footer")

# One translator per request or job keeps the language out of shared state.
de = i18n.fixed_t("de")
puts de.("welcome", name: "Jonas")
puts de.("cart.items", count: 1)
puts de.("footer") # falls back to English

ur = i18n.fixed_t("ur")
puts "#{ur.('cart.items', count: 2)} (#{i18n.dir('ur')})"
