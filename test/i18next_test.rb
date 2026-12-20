# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "bigdecimal"

class I18nextTest < Minitest::Test
  RESOURCES = {
    en: {
      translation: {
        welcome: "Welcome, {{name}}!",
        inbox: { title: "Inbox", count_one: "{{count}} message", count_other: "{{count}} messages", count_zero: "No messages" },
        greeting: "Hi $t(user.name)",
        user: { name: "{{first}} {{last}}" },
        role_admin: "Administrator",
        role: "Member",
        price: "Total: {{amount, money}}",
        price_cached: "Total: {{amount, money2(currency: EUR)}}",
        tags: %w[ruby rails],
        nested_html: "<b>{{- html}}</b>"
      },
      mail: { subject: "Hello from {{app}}" }
    },
    de: {
      translation: {
        welcome: "Willkommen, {{name}}!",
        inbox: { count_one: "{{count}} Nachricht", count_other: "{{count}} Nachrichten" }
      }
    },
    ru: { translation: { inbox: { count_one: "{{count}} сообщение", count_few: "{{count}} сообщения",
                                  count_many: "{{count}} сообщений", count_other: "{{count}} сообщения" } } }
  }.freeze

  def setup
    @i18n = I18next.new(lng: "en", fallback_lng: "en", ns: %w[translation mail], resources: RESOURCES)
  end

  def test_basic_lookup_and_interpolation
    assert_equal "Welcome, Ada!", @i18n.t("welcome", name: "Ada")
    assert_equal "Welcome, Ada!", @i18n.t(:welcome, name: "Ada")
    assert_equal "Welcome, Ada!", @i18n.t("welcome", { "name" => "Ada" })
    assert_equal "Welcome, &lt;b&gt;!", @i18n.t("welcome", name: "<b>")
    assert_equal "<b><i>x</i></b>", @i18n.t("nested_html", html: "<i>x</i>")
    assert_equal "Inbox", @i18n.t("inbox.title")
    assert_equal "Hello from Shop", @i18n.t("mail:subject", app: "Shop")
    assert_equal "Hello from Shop", @i18n.t("subject", ns: "mail", app: "Shop")
  end

  def test_plurals_and_languages
    assert_equal "No messages", @i18n.t("inbox.count", count: 0)
    assert_equal "1 message", @i18n.t("inbox.count", count: 1)
    assert_equal "4 messages", @i18n.t("inbox.count", count: 4)
    assert_equal "4 Nachrichten", @i18n.t("inbox.count", count: 4, lng: "de")
    assert_equal "0 Nachrichten", @i18n.t("inbox.count", count: 0, lng: "de-CH")
    assert_equal "21 сообщение", @i18n.t("inbox.count", count: 21, lng: "ru")
    assert_equal "5 сообщений", @i18n.t("inbox.count", count: 5, lng: "ru")
    assert_equal "2.5 messages", @i18n.t("inbox.count", count: BigDecimal("2.5"))
    assert_equal "1 message", @i18n.t("inbox.count", count: Rational(2, 2))
  end

  def test_context_nesting_and_defaults
    assert_equal "Administrator", @i18n.t("role", context: "admin")
    assert_equal "Member", @i18n.t("role", context: "guest")
    assert_equal "Hi Ada Lovelace", @i18n.t("greeting", first: "Ada", last: "Lovelace")
    assert_equal "Fallback text", @i18n.t("missing.key", "Fallback text")
    assert_equal "Hi Bo", @i18n.t("missing.key", default_value: "Hi {{name}}", name: "Bo")
    assert_equal "missing.key", @i18n.t("missing.key")
    assert_equal "Welcome, Ada!", @i18n.t(%w[nope welcome], name: "Ada")
  end

  def test_objects_and_arrays
    assert_equal %w[ruby rails], @i18n.t("tags", return_objects: true)
    assert_equal "ruby, rails", @i18n.t("tags", join_arrays: ", ")
    title = @i18n.t("inbox", return_objects: true)
    assert_equal "Inbox", title["title"]
    assert_equal "inbox", @i18n.t("inbox")
  end

  def test_change_language_and_fallbacks
    assert_same @i18n, @i18n.change_language("de-AT")
    assert_equal "de-AT", @i18n.language
    assert_equal %w[de-AT de en], @i18n.languages
    assert_equal "de", @i18n.resolved_language
    assert_equal "Willkommen, Ada!", @i18n.t("welcome", name: "Ada")
    assert_equal "Inbox", @i18n.t("inbox.title")
  end

  def test_fixed_t
    de = @i18n.fixed_t("de")
    assert_equal "Willkommen, Bo!", de.("welcome", name: "Bo")
    inbox = @i18n.fixed_t("ru", nil, "inbox")
    assert_equal "3 сообщения", inbox.call("count", count: 3)
    mail = @i18n.get_fixed_t(nil, "mail")
    assert_equal "Hello from X", mail.t("subject", app: "X")
    assert_equal ["Willkommen, Ann!"], [{ name: "Ann" }].map { |data| de.("welcome", **data) }
  end

  def test_exists
    assert @i18n.exists?("welcome")
    assert @i18n.exists?("mail:subject")
    refute @i18n.exists?("nope")
    assert @i18n.exists?("inbox.count", count: 3)
  end

  def test_formatters
    @i18n.add_formatter("money") { |value, lng, options| format("$%.2f (%s, %s)", value, lng, options["interpolationkey"]) }
    assert_equal "Total: $5.00 (en, amount)", @i18n.t("price", amount: 5)
    factories = 0
    @i18n.add_cached_formatter("money2") do |lng, options|
      factories += 1
      ->(value) { "#{options['currency']} #{value} #{lng}" }
    end
    assert_equal "Total: EUR 3 en", @i18n.t("price_cached", amount: 3)
    assert_equal "Total: EUR 4 en", @i18n.t("price_cached", amount: 4)
    assert_equal 1, factories
  end

  def test_unknown_formatter_leaves_value
    assert_equal "Total: 7", @i18n.t("price", amount: 7)
  end

  def test_post_processors
    @i18n.add_post_processor("shout") { |value, *| value.upcase }
    assert_equal "WELCOME, ADA!", @i18n.t("welcome", name: "Ada", post_process: "shout")
    wrapper = Struct.new(:name) do
      def process(value, _key, _options, _translator) = "[#{value}]"
    end
    @i18n.use(wrapper.new("brackets"))
    assert_equal "[Inbox]", @i18n.t("inbox.title", post_process: %w[brackets])
  end

  def test_missing_key_handler_and_events
    seen = []
    events = []
    i18n = I18next.new(lng: "de", fallback_lng: "en", resources: RESOURCES, save_missing: true,
                       missing_key_handler: ->(lngs, ns, key, fallback, _update, _opts) { seen << [lngs, ns, key, fallback] })
    i18n.on("missingKey") { |lngs, _ns, key, _res| events << [lngs, key] }
    i18n.on("languageChanged") { |lng| events << [:lng, lng] }
    i18n.t("new.key", default_value: "New")
    i18n.change_language("en")
    assert_equal [[["en"], "translation", "new.key", "New"]], seen
    assert_equal [[["en"], "new.key"], [:lng, "en"]], events
  end

  def test_save_missing_without_handler_adds_to_store
    i18n = I18next.new(lng: "en", resources: { en: { translation: {} } }, save_missing: true)
    assert_equal "Fresh", i18n.t("fresh", default_value: "Fresh")
    assert_equal "Fresh", i18n.get_resource("en", "translation", "fresh")
  end

  def test_return_details
    details = @i18n.t("inbox.count", count: 2, lng: "de", return_details: true)
    assert_kind_of I18next::Details, details
    assert_equal "2 Nachrichten", details.res
    assert_equal "de", details.used_lng
    assert_equal "inbox.count_other", details.exact_used_key
    assert_equal({ "count" => 2 }, details.used_params)
  end

  def test_resources_api
    @i18n.add_resource("en", "translation", "added.key", "Added")
    @i18n.add_resources("en", "translation", { "bulk" => "Bulk {{x}}" })
    @i18n.add_resource_bundle("fr", "translation", { welcome: "Bienvenue, {{name}} !" }, true, true)
    assert_equal "Added", @i18n.t("added.key")
    assert_equal "Bulk 1", @i18n.t("bulk", x: 1)
    assert_equal "Bienvenue, Zoé !", @i18n.t("welcome", lng: "fr", name: "Zoé")
    assert @i18n.resource_bundle?("fr", "translation")
    assert_equal({ "welcome" => "Bienvenue, {{name}} !" }, @i18n.get_resource_bundle("fr", "translation"))
    @i18n.remove_resource_bundle("fr", "translation")
    refute @i18n.resource_bundle?("fr", "translation")
  end

  def test_load_directory
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "es"))
      File.write(File.join(dir, "es", "translation.json"), JSON.generate({ "welcome" => "¡Hola, {{name}}!" }))
      File.write(File.join(dir, "es", "common.json"), JSON.generate({ "ok" => "Vale" }))
      i18n = I18next.new(lng: "es", fallback_lng: "en", resources: RESOURCES).load_directory(dir)
      assert_equal "¡Hola, Eva!", i18n.t("welcome", name: "Eva")
      assert_equal "Vale", i18n.t("common:ok")
      assert_equal "Inbox", i18n.t("inbox.title")
      assert_equal({ "es" => { "common" => { "ok" => "Vale" }, "translation" => { "welcome" => "¡Hola, {{name}}!" } } },
                   I18next.read_directory(dir))
    end
  end

  def test_read_directory_with_flat_pattern
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "en.json"), '{"a":"A"}')
      assert_equal({ "en" => { "translation" => { "a" => "A" } } }, I18next.read_directory(dir, pattern: "{{lng}}.json"))
    end
  end

  def test_snake_case_and_camel_case_init_options
    a = I18next.new(lng: "en", key_separator: false, resources: { en: { translation: { "a.b" => "flat" } } })
    b = I18next.new("lng" => "en", "keySeparator" => false, "resources" => { "en" => { "translation" => { "a.b" => "flat" } } })
    assert_equal "flat", a.t("a.b")
    assert_equal "flat", b.t("a.b")
    c = I18next.new(lng: "en", interpolation: { escape_value: false, default_variables: { app: "Shop" } },
                    resources: { en: { translation: { x: "{{name}} @ {{app}}" } } })
    assert_equal "<b> @ Shop", c.t("x", name: "<b>")
  end

  def test_interpolation_data_keeps_its_names
    i18n = I18next.new(lng: "en", resources: { en: { translation: { x: "{{user_name}} / {{order.total_price}}" } } })
    assert_equal "Ann / 9", i18n.t("x", user_name: "Ann", order: { total_price: 9 })
  end

  def test_dir
    assert_equal "rtl", @i18n.dir("ar")
    assert_equal "rtl", @i18n.dir("he-IL")
    assert_equal "ltr", @i18n.dir("de")
    assert_equal "ltr", @i18n.dir("uz-Latn")
    assert_equal "ltr", @i18n.dir
  end

  def test_clone_instance
    clone = @i18n.clone_instance(lng: "de")
    assert_equal "de", clone.language
    assert_equal "en", @i18n.language
    assert_equal "Willkommen, A!", clone.t("welcome", name: "A")
    clone.add_resource("de", "translation", "shared", "shared store")
    assert_equal "shared store", @i18n.t("shared", lng: "de")
    forked = @i18n.clone_instance(fork_resource_store: true)
    forked.add_resource("en", "translation", "only_fork", "fork")
    assert_equal "only_fork", @i18n.t("only_fork")
    assert_equal "fork", forked.t("only_fork")
  end

  def test_cimode
    i18n = I18next.new(lng: "cimode", resources: RESOURCES)
    assert_equal "welcome", i18n.t("welcome", name: "x")
  end

  def test_nesting_loop_raises
    i18n = I18next.new(lng: "en", resources: { en: { translation: { a: "$t(b)", b: "$t(a)" } } })
    assert_equal "", i18n.t("a") # i18next stops a direct loop and inserts nothing
    assert_raises(I18next::NestingError) { i18n.t("a", context: "x") }
  end

  def test_versions
    assert_match(/\A\d+\.\d+\.\d+\z/, I18next::VERSION)
    assert_equal "27.2.15", I18next::I18NEXT_VERSION
  end
end
