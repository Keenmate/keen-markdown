# Changelog

All notable changes to `keen_markdown` are documented here. Format based on
[Keep a Changelog](https://keepachangelog.com/en/1.0.0/). Pre-release, so everything lives
under Unreleased until the first tagged version.

## [Unreleased]

### Added — Dual-theme (light/dark) code highlighting (2026-08-04)

Code is now highlighted **once** for both light and dark, via Lumis' `:html_multi_themes` formatter
with `default_theme: "light-dark()"` — every token colour and the block background is emitted as
`light-dark(<light>, <dark>)`, so code follows the page's CSS `color-scheme` with no client JS, no
re-highlight and no doubled markup. Applies to explicit `:::code`/`example` blocks (via
`Renderer.highlight`) and prose fences (via `mdex_opts`) alike.

- **`Context`** gains a `:dark_theme` (default `"github_dark"`; light stays `:theme` /
  `"github_light"`) and a `multi_themes_formatter/3` helper; `lumis_opts/2` and `mdex_opts/1` use it.
  A consumer toggles modes by putting `color-scheme: dark` in scope (e.g. a `.pa-mode-dark` class).
- **Determinism fix** — Lumis lists the theme identifiers in the `<pre>` class in a non-deterministic
  order (`lumis-themes light dark` vs `… dark light`); rendering must be byte-stable for content-hash
  dedup, so `Renderer.normalize_themes/1` sorts them (colours are already deterministic). New tests
  cover the `light-dark()` output and 25-render byte-determinism.

### Added — Presentation profiles: the generated vocabulary is consumer-owned (2026-08-04)

The generic extensions no longer hardcode `kd-*` class strings — the class/markup vocabulary is
now a **profile** the consumer supplies, so keen-docs, cafeindustrial.cz and a pure-admin page can
each get their own markup from the same document. The engine owns a **default**, never a mandate.

- **`KeenMarkdown.Profile`** — a struct with two override levels, both optional and merged over the
  default: **Level 1** `classes` (slot → class string; a rebrand, same structure) and **Level 2**
  `components` (slot → `(assigns, cls) -> iodata`; the *whole* markup — a different element, BEM,
  or a HEEx component tag). `resolve/1` reads `opts[:profile]` → `config :keen_markdown, :profile`
  → the built-in default; accepts a `%Profile{}`, a `classes`/`components` map, or a module with
  `profile/0`.
- **Default vocabulary is now BEM `km-*`** (`km-card`, `km-card__header`, `km-callout--warning`,
  `km-columns__span`, `km-col__header--blue`, `km-code--example`, `km-directive--<name>`). The old
  default was `kd-*` ("keen-**d**ocs" — a consumer's brand baked into the engine); it's now `km-*`
  ("keen-**m**arkdown", the engine's own), and `kd-*` is just what *one* consumer may override to.
- **`Context`** carries the resolved `profile` and exposes `class/2` and `component/4`; the generic
  extensions (`Blocks`, `Layout`, `Code`, `Example`) and the renderer's unknown-directive / plain-
  fence fallbacks render through it. `Mermaid`/`OpenGraph` emit no vocabulary classes and are
  unchanged.
- **`Layout` now passes each column's width into the `:col` assigns** — `width: {part, total}`
  parsed from the `cols=` spec (`{80, 100}` for the first of `80/20`, `{1, 3}` for an equal third),
  or `nil` for a standalone `:::col`. The engine default ignores it (the container sizes columns);
  a profile can use it to size each column itself — e.g. a flex grid where width lives on the
  column. Additive: default output byte-identical, all tests unchanged.
- Tests: assertions moved to `km-*`; new `profile_test.exs` covers Level 1, Level 2, partial merge,
  string keys and `resolve/1` precedence. `Context.next_id/next_demo_id` id prefixes are unchanged
  (a caller-supplied concern, e.g. keen-docs' demo pairing) — this is about the *class* vocabulary.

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
