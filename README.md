# keen_markdown

An extensible **markdown-superset rendering engine** for Elixir. Extracted from
[`keen-docs`](../keen-docs) so any Phoenix app — a docs site, a content portal like
[`cafeindustrial-cz`](../cafeindustrial-cz) — can author content as markdown and render
it into its own layout.

A document is YAML front matter + a body that mixes GFM markdown with two extension
points:

- **Container directives** — `:::name{attrs} … :::`, nestable (`columns` > `col` > `card`).
- **Role-flagged code fences** — ` ```lang flag ` (e.g. ` ```elixir example `).

Rendering returns a `KeenMarkdown.Output` of **page regions** — `head` / `body` /
`footer` plus deduplicated assets and a table of contents — not a single HTML string,
so each contribution (a meta tag, a diagram runtime, a footer script) lands where it
belongs. Code is highlighted **server-side** (MDEx + Lumis), so there is no
client-side highlighter and no FOUC.

## Usage

```elixir
output = KeenMarkdown.render(File.read!("page.md"))

output.meta                                # parsed front matter
KeenMarkdown.Output.body_html(output)      # the rendered body
KeenMarkdown.Output.head_html(output)      # <head> contributions (og tags, styles…)
KeenMarkdown.Output.footer_html(output)    # end-of-body scripts
output.toc                                 # [%{level:, id:, text:}]
```

## Styling

The engine ships **no CSS**. It emits classed HTML (`kd-columns`, `kd-card`,
`kd-callout`, `kd-showcase`, `pre.mermaid`, …) and **inline-styled** code — Lumis'
`html_inline` formatter writes highlight colours directly onto each span, so
highlighting needs no stylesheet and never flashes. How the structural classes *look*
is a presentation concern the consuming app owns; style the `kd-*` classes to match
your own theme. (See keen-docs' `priv/web/keendocs.css` for a worked example.)

## Built-in extensions (generic)

| Extension | Provides |
|---|---|
| `KeenMarkdown.Extensions.Layout` | `:::columns` / `:::col` / `:::showcase` (CSS-grid `fr` ratios) |
| `KeenMarkdown.Extensions.Blocks` | `:::card`, `:::callout{type=…}` |
| `KeenMarkdown.Extensions.Example` | ` ```lang example ` — highlighted, copyable source |
| `KeenMarkdown.Extensions.Mermaid` | ` ```mermaid ` diagrams (runtime loaded once) |
| `KeenMarkdown.Extensions.OpenGraph` | OG / Twitter meta tags from front matter |

## Writing an extension

Implement `KeenMarkdown.Extension` (all callbacks optional) and register it:

```elixir
config :keen_markdown,
  extensions: KeenMarkdown.Context.default_extensions() ++ [MyApp.Diagrams]
```

or per render: `KeenMarkdown.render(source, extensions: [...])`. An extension's
`render/2` returns `{iodata, context}`, so one block can emit markup *and* register a
head tag, a footer script or a deduplicated page asset. keen-docs adds its own
extensions (live web-component demos, jsdelivr CDN packages, keen-phoenix-svelte
islands) on top of this generic set.
