defmodule KeenMarkdown do
  @moduledoc """
  An extensible markdown-superset rendering engine.

  A document is a YAML front-matter block followed by a body that mixes ordinary
  (GFM) markdown with two extension points:

    * nestable container directives — `:::name{attrs} … :::`
    * role-flagged code fences — ` ```lang flag `

  Rendering returns a `KeenMarkdown.Output` of **page regions** (head / body / footer)
  plus deduplicated assets and a table of contents, so a host page shell can place
  each contribution where it belongs. Code is highlighted server-side (MDEx + Lumis).

  ## Usage

      output = KeenMarkdown.render(File.read!("page.md"))

      output.meta                     # parsed front matter
      KeenMarkdown.Output.body_html(output)
      KeenMarkdown.Output.head_html(output)
      KeenMarkdown.Output.footer_html(output)
      output.toc                      # [%{level:, id:, text:}]

  ## Extensions

  What `:::name` blocks and fence roles are available is entirely up to the installed
  extensions. The built-in generic set (`KeenMarkdown.Context.default_extensions/0`)
  covers layout, cards/callouts, `example` fences, mermaid and Open Graph. A host adds
  its own — see `KeenMarkdown.Extension`:

      config :keen_markdown, extensions: KeenMarkdown.Context.default_extensions() ++ [MyApp.Foo]

  or per call:

      KeenMarkdown.render(source, extensions: [KeenMarkdown.Extensions.Layout, MyApp.Foo])

  ## Presentation profiles

  *What* the generic vocabulary renders to is not fixed. The generic extensions emit a default
  BEM `km-*` vocabulary, but a consumer can swap the class names (Level 1) or the whole markup
  (Level 2) via a `KeenMarkdown.Profile` — so the same document can drive keen-docs, a
  pure-admin page or another site, each with its own classes/components:

      config :keen_markdown, :profile, %KeenMarkdown.Profile{classes: %{card: "pa-card"}}
      KeenMarkdown.render(source, profile: MyApp.Markup.profile())
  """

  alias KeenMarkdown.{Context, DirectiveParser, Frontmatter, Output, Renderer}

  @doc """
  Render a full document string (front matter + body) to a `KeenMarkdown.Output`.

  The parsed front matter is carried on `output.meta` and passed to document hooks;
  an explicit `:meta` option, if given, takes precedence.

  Options are forwarded to `KeenMarkdown.Context.new/1` (`:extensions`, `:theme`).
  """
  @spec render(String.t(), keyword()) :: Output.t()
  def render(source, opts \\ []) when is_binary(source) do
    {meta, body} = Frontmatter.split(source)
    opts = Keyword.put_new(opts, :meta, meta)

    render_body(body, opts)
  end

  @doc """
  Render a document body that has **already** been split from its front matter.

  Use when the caller parsed front matter itself and wants to pass `:meta` explicitly.
  """
  @spec render_body(String.t(), keyword()) :: Output.t()
  def render_body(body, opts \\ []) when is_binary(body) do
    # Resolve the extension set once so the parser (which raw-captures some directives) and
    # the renderer's context agree on the exact same list.
    extensions = Keyword.get_lazy(opts, :extensions, &Context.configured_extensions/0)
    opts = Keyword.put(opts, :extensions, extensions)

    body
    |> DirectiveParser.parse(Context.raw_directives(extensions))
    |> Renderer.render(opts)
  end
end
