# frozen_string_literal: true

require "test_helper"

class LocaleTest < Minitest::Test
  include NodeHelper

  def test_canonical_case
    assert_equal "en-US", I18next::Locale.canonicalize("EN-us")
    assert_equal "zh-Hant-TW", I18next::Locale.canonicalize("zh-hant-tw")
    assert_equal "sr-Latn-RS", I18next::Locale.canonicalize("SR-LATN-rs")
    assert_equal "es-419", I18next::Locale.canonicalize("es-419")
  end

  def test_aliases
    assert_equal "he-IL", I18next::Locale.canonicalize("iw-IL")
    assert_equal "id", I18next::Locale.canonicalize("in")
    assert_equal "de-DE", I18next::Locale.canonicalize("de-DD")
  end

  def test_invalid
    %w[e abcd en--US en-a 1234 en-US-x].each do |tag|
      assert_raises(I18next::InvalidLocaleError, tag) { I18next::Locale.canonicalize(tag) }
    end
  end

  # A few dozen rare composite aliases (sign languages, old variants) are not applied.
  def test_matches_intl_get_canonical_locales
    require_node!
    pairs = node_json("locales.mjs")
    same = pairs.count do |tag, want|
      got = begin
        I18next::Locale.canonicalize(tag)
      rescue I18next::InvalidLocaleError
        nil
      end
      got == want
    end
    assert_operator same.fdiv(pairs.length), :>, 0.98, "#{same} of #{pairs.length}"
  end
end
