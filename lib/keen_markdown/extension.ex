defmodule KeenMarkdown.Extension do
  @moduledoc """
  Behaviour for a keen_markdown extension.

  Extensions are **installed and configured by the host application** — they widen
  what authored markdown is allowed to use. Content stays pure data: a document never
  ships code, it just uses whatever the host has installed.

      config :keen_markdown, extensions: [KeenMarkdown.Extensions.Layout, MyApp.Diagrams]

  or, per render:

      KeenMarkdown.render(source, extensions: [KeenMarkdown.Extensions.Layout])

  An extension may hook in at four points, all optional:

    * `c:directives/0` — the `:::name` blocks it renders.
    * `c:fences/0` — the fence keys it renders. A key matches a fence *flag*
      (` ```js run `) or, failing that, the fence *language* (` ```mermaid `).
    * `c:document/3` — a whole-document hook that contributes without rendering
      anything inline (OG/meta tags built from front matter, for example).
    * `c:finalize/1` — runs *after* the body is rendered, for contributions that
      depend on what the page turned out to contain. `document/3` cannot know that
      yet; a manifest listing every island on the page needs it.
    * `c:transform_markdown/2` — rewrites the **base markdown AST** before it becomes
      HTML. This is how a consumer redefines built-in constructs: render `##` as
      `<div class="header-2">…</div>`, wrap every list, add anchors, etc. The `:::`
      directive and fence layers are keen_markdown's own grammar; this hook reaches the
      CommonMark grammar underneath (comrak's `MDEx.Document`), which the directive
      system does not otherwise expose.

  `c:render/2` returns `{iodata, context}` rather than a string. That is what lets
  one block emit markup *and* register a page asset, a footer script or a head tag —
  see `KeenMarkdown.Output`.

  An extension that has to remember something across blocks keeps it in the context's
  private store (`KeenMarkdown.Context.put_private/3`), keyed by its own module,
  rather than in process state.
  """

  alias KeenMarkdown.{Context, DirectiveParser}

  @doc "Directive names (`:::name`) this extension renders."
  @callback directives() :: [String.t()]

  @doc """
  Directive names whose body is captured **verbatim** (`{:raw, text}`) rather than parsed
  as nested markdown — for blocks whose content is source code (`:::code`, `:::demo`). Must
  be a subset of `c:directives/0`.
  """
  @callback raw_directives() :: [String.t()]

  @doc "Fence keys this extension renders — matched against fence flags, then the language."
  @callback fences() :: [String.t()]

  @doc "Render one node, returning its markup and the updated context."
  @callback render(DirectiveParser.node_t(), Context.t()) :: {iodata(), Context.t()}

  @doc "Contribute to the document as a whole, before body rendering."
  @callback document(meta :: map(), tree :: [DirectiveParser.node_t()], Context.t()) :: Context.t()

  @doc "Contribute after body rendering, once what the page contains is known."
  @callback finalize(Context.t()) :: Context.t()

  @doc """
  Rewrite the base-markdown AST of a `{:markdown, text}` run before it is turned into
  HTML. Receives comrak's `MDEx.Document` and returns `{document, context}`.

  This is the seam for redefining built-in CommonMark constructs — e.g. turning every
  `## x` into `<div class="header-2">x</div>` by replacing `MDEx.Heading` nodes:

      def transform_markdown(doc, ctx) do
        doc =
          MDEx.traverse_and_update(doc, fn
            %MDEx.Heading{level: l, nodes: n} ->
              %MDEx.HtmlBlock{literal: ~s(<div class="header-\#{l}">\#{MDEx.to_html!(%MDEx.Document{nodes: n})}</div>)}
            node -> node
          end)

        {doc, ctx}
      end
  """
  @callback transform_markdown(MDEx.Document.t(), Context.t()) :: {MDEx.Document.t(), Context.t()}

  @optional_callbacks directives: 0, raw_directives: 0, fences: 0, render: 2, document: 3,
                      finalize: 1, transform_markdown: 2

  @doc """
  Convenience `use` that declares the behaviour and defaults the list callbacks to
  empty, so an extension only implements the hooks it actually has.
  """
  defmacro __using__(_opts) do
    quote do
      @behaviour KeenMarkdown.Extension

      @impl true
      def directives, do: []

      @impl true
      def raw_directives, do: []

      @impl true
      def fences, do: []

      defoverridable directives: 0, raw_directives: 0, fences: 0
    end
  end
end
