# Changelog

## 0.1.0 (2026-12-20)

First release, following i18next 27.2.15.

- `I18next.new` / `I18next::Instance` with `t`, `exists?`, `change_language`,
  `fixed_t` (key prefix, namespace, language), `dir`, `clone_instance`,
  resource methods and events.
- Keys, nested objects, flat keys, namespaces (`ns:key`, `ns:` option,
  `fallback_ns`), natural-language keys, custom key / namespace separators.
- Plurals with the CLDR rules that Node's `Intl.PluralRules` uses (cardinal
  and ordinal, `_zero` for 0), context, plural context, default values per
  plural form.
- Interpolation (`{{var}}`, `{{- unescaped}}`, nested data, default
  variables, custom prefix and suffix, `skipOnVariables`), formats with your
  own formatters, `$t()` nesting with options and formats, post-processors.
- Fallback languages (string, list, per-language hash), `load`,
  `supported_lngs`, `lower_case_lng`, cimode, `return_objects`,
  `join_arrays`, `return_details`, missing-key handlers and `save_missing`.
- `load_directory` / `I18next.read_directory` for `locales/<lng>/<ns>.json`.
- Options in snake_case or camelCase.
- Checked against i18next on hand-written scenarios and thousands of random
  ones, and against `Intl.PluralRules` for every CLDR locale.
