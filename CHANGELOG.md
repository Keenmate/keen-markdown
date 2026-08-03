# Changelog

All notable changes to `keen_markdown` are documented here. Format based on
[Keep a Changelog](https://keepachangelog.com/en/1.0.0/). Pre-release, so everything lives
under Unreleased until the first tagged version.

## [Unreleased]

### Added — Raw-body directives + `:::code` (2026-08-03)

A directive can now capture its body **verbatim** instead of parsing it as nested markdown —
so a code/demo block whose content is source (not prose) is a first-class directive, and the
authoring vocabulary can drop overloaded fence *role flags* in favor of explicit directives.

- **`Extension.raw_directives/0`** — new optional callback listing directive names whose body
  is raw. `use KeenMarkdown.Extension` defaults it to `[]`, so existing extensions are
  unaffected.
- **`DirectiveParser`** — new `parse/2` takes the raw-name set; a raw directive holds a single
  `{:raw, text}` child captured verbatim to the matching close, tracking `:::` open/close
  **depth** so a balanced directive example (a whole `:::demo … :::`) survives inside a
  `:::code` block. New `{:raw, text}` node shape; `parse/1` still defaults to no raw directives
  (fully backward compatible).
- **`KeenMarkdown.render`/`render_body`** resolve the extension set once and thread the raw
  directive names into the parser, so the parser and the renderer's context always agree.
- **`Renderer`** gains a defensive `{:raw, text}` clause (escaped text) for a raw child that
  reaches the renderer standalone.
- **`KeenMarkdown.Extensions.Code`** — new generic extension: `:::code{lang=…}` renders a
  highlighted `kd-code` block from a raw body, so a sample can contain `:::`/fence syntax
  without being parsed. Added to the default extension set (alongside the legacy `example`
  fence role).

Additive throughout — the existing suite is unchanged; new tests cover raw-body capture,
balanced-nesting survival, and the non-raw fallback. 59 tests, 0 failures.
