# frozen_string_literal: true

require "test_helper"

class PluralRulesTest < Minitest::Test
  include NodeHelper

  def test_english
    assert_equal "one", I18next::PluralRules.select("en", 1)
    assert_equal "other", I18next::PluralRules.select("en", 0)
    assert_equal "other", I18next::PluralRules.select("en", 1.5)
    assert_equal %w[one other], I18next::PluralRules.categories("en")
  end

  def test_english_ordinals
    expected = { 1 => "one", 2 => "two", 3 => "few", 4 => "other", 11 => "other", 12 => "other", 13 => "other",
                 21 => "one", 22 => "two", 23 => "few", 101 => "one", 111 => "other" }
    expected.each { |n, cat| assert_equal cat, I18next::PluralRules.select("en", n, type: :ordinal), n.to_s }
  end

  def test_slavic_and_arabic
    assert_equal %w[one few many other], I18next::PluralRules.categories("ru")
    assert_equal "one", I18next::PluralRules.select("ru", 21)
    assert_equal "few", I18next::PluralRules.select("ru", 22)
    assert_equal "many", I18next::PluralRules.select("ru", 11)
    assert_equal "other", I18next::PluralRules.select("ru", 1.5)
    assert_equal %w[zero one two few many other], I18next::PluralRules.categories("ar")
    assert_equal "zero", I18next::PluralRules.select("ar", 0)
    assert_equal "many", I18next::PluralRules.select("ar-EG", 11)
  end

  def test_regional_rules_and_fallbacks
    assert_equal "one", I18next::PluralRules.select("pt-PT", 1)
    assert_equal "one", I18next::PluralRules.select("pt-BR", 0)
    assert_equal "other", I18next::PluralRules.select("pt-PT", 0)
    assert_equal %w[one other], I18next::PluralRules.categories("de-AT")
    assert_equal ["other"], I18next::PluralRules.categories("ja-JP")
    assert_equal %w[one other], I18next::PluralRules.categories("xx")
  end

  def test_rounds_to_three_fraction_digits_like_intl
    assert_equal "one", I18next::PluralRules.select("en", 1.0004)
    assert_equal "other", I18next::PluralRules.select("en", 1.0005)
  end

  def test_rejects_malformed_tags
    assert_raises(I18next::InvalidLocaleError) { I18next::PluralRules.new("e") }
    assert_raises(I18next::InvalidLocaleError) { I18next::PluralRules.new("en--US") }
  end

  def test_matches_intl_plural_rules_for_every_cldr_locale
    require_node!
    data = node_json("plurals.mjs")
    checked = 0
    data["out"].each do |locale, type, categories, selections|
      if categories == "ERR"
        assert_raises(I18next::InvalidLocaleError, locale) { I18next::PluralRules.new(locale, type: type) }
        next
      end
      rules = I18next::PluralRules.new(locale, type: type)
      assert_equal categories, rules.categories.sort.join(" "), "#{locale} #{type} categories"
      mine = data["nums"].map { |n| rules.select(n) }
      assert_equal selections.split(","), mine, "#{locale} #{type}"
      checked += 1
    end
    assert_operator checked, :>, 1500
  end
end
