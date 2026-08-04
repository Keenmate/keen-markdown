defmodule KeenMarkdown.Renderer do
  @moduledoc """
  Renders a `KeenMarkdown.DirectiveParser` node tree into a `KeenMarkdown.Output` —
  page regions, not a single HTML string.

  The renderer itself knows almost nothing about the authoring vocabulary. Every
  `:::directive` and every fence role is provided by an extension registered in the
  `KeenMarkdown.Context`; the built-in layout, block, example and diagram support are
  just the extensions that ship in the box. What is left here is the dispatch loop,
  plain markdown text, and the fallback for unclaimed nodes.

  Markdown and code are highlighted server-side (MDEx + Lumis, inline styles), so
  there is no client-side highlighter and no FOUC.
  """

  alias KeenMarkdown.{Context, DirectiveParser, HTML, Output}

  @heading_re ~r|<h([1-6]) id="([^"]*)"[^>]*>(.*?)</h\1>|s
  @tag_re ~r/<[^>]*>/

  @doc """
  Render a node tree to an `Output`.

  Options are passed to `KeenMarkdown.Context.new/1` — `:extensions`, `:meta` and
  `:theme`.
  """
  @spec render([DirectiveParser.node_t()], keyword()) :: Output.t()
  def render(nodes, opts \\ []) when is_list(nodes) do
    ctx = opts |> Context.new() |> run_document_hooks(nodes)
    {html, ctx} = render_nodes(nodes, ctx)

    ctx
    |> Context.put_body(html)
    |> run_finalize_hooks()
    |> Context.finalize()
  end

  @doc """
  Render a list of nodes, threading the context.

  Extensions call this to render their own children.
  """
  @spec render_nodes([DirectiveParser.node_t()], Context.t()) :: {iodata(), Context.t()}
  def render_nodes(nodes, ctx) when is_list(nodes) do
    {html, ctx} =
      Enum.reduce(nodes, {[], ctx}, fn node, {acc, ctx} ->
        {html, ctx} = render_node(node, ctx)
        {[html | acc], ctx}
      end)

    {Enum.reverse(html), ctx}
  end

  @doc "Highlight a code string server-side, at the context's theme."
  @spec highlight(String.t(), String.t() | nil, Context.t()) :: iodata()
  def highlight(code, lang, ctx) do
    code |> Lumis.highlight!(Context.lumis_opts(ctx, language(lang))) |> normalize_themes()
  end

  # Lumis' multi-themes formatter lists the theme identifiers in the <pre> class in a
  # non-deterministic order (`lumis-themes light dark` vs `… dark light`). Rendering must be
  # byte-deterministic (content-hash dedup, §4), so sort them. The colours (`light-dark(l, d)`)
  # are already deterministic; only this class-list order varies.
  @themes_class_re ~r/(class="lumis lumis-themes )([a-z0-9 _-]+)"/

  @spec normalize_themes(iodata()) :: String.t()
  def normalize_themes(html) do
    html
    |> IO.iodata_to_binary()
    |> then(fn s ->
      Regex.replace(@themes_class_re, s, fn _, prefix, themes ->
        sorted = themes |> String.split(" ", trim: true) |> Enum.sort() |> Enum.join(" ")
        ~s(#{prefix}#{sorted}")
      end)
    end)
  end

  @doc "MDEx options for this context — GFM on, raw HTML allowed, heading ids generated."
  @spec mdex_opts(Context.t()) :: keyword()
  def mdex_opts(%Context{theme: theme, dark_theme: dark}) do
    [
      extension: [
        table: true,
        strikethrough: true,
        autolink: true,
        tasklist: true,
        footnotes: true,
        header_id_prefix: ""
      ],
      # Content is trusted: it is authored, not user-supplied, so prose may use inline
      # HTML (<kbd>, <sup>, …). A host that renders untrusted input should flip this off.
      render: [unsafe: true],
      # Prose fenced code uses the same dual-theme (light-dark()) highlighting as explicit
      # :::code blocks, so it follows the page color-scheme. MDEx supplies the per-fence language.
      syntax_highlight: [engine: :lumis, opts: [formatter: Context.multi_themes_formatter(theme, dark)]]
    ]
  end

  # ---- dispatch ----

  defp render_node({:directive, name, _attrs, children} = node, ctx) do
    case Context.directive_handler(ctx, name) do
      nil ->
        # Unknown directive: keep the children rather than dropping the block.
        {html, ctx} = render_nodes(children, ctx)
        base = Context.class(ctx, :directive)
        {[~s(<div class="#{base} #{base}--#{HTML.esc(name)}">), html, "</div>"], ctx}

      module ->
        module.render(node, ctx)
    end
  end

  defp render_node({:fence, lang, flags, code} = node, ctx) do
    case Context.fence_handler(ctx, flags, lang) do
      nil -> {[~s(<div class="#{Context.class(ctx, :code)}">), highlight(code, lang, ctx), "</div>"], ctx}
      module -> module.render(node, ctx)
    end
  end

  # A raw-body directive's content, if it ever reaches the renderer standalone (its owning
  # extension normally consumes it): emit as escaped text, never as markdown.
  defp render_node({:raw, text}, ctx), do: {HTML.esc(text), ctx}

  # No markdown transform installed: the one-shot string → HTML path (fastest).
  defp render_node({:markdown, text}, %Context{markdown_hooks: []} = ctx) do
    html = text |> MDEx.to_html!(mdex_opts(ctx)) |> normalize_themes()
    {html, collect_headings(html, ctx)}
  end

  # A transform is installed: parse to comrak's AST, let extensions rewrite base
  # constructs (## → <div>, custom lists…), then render. Only pay the parse cost when
  # someone actually redefines the base grammar.
  defp render_node({:markdown, text}, ctx) do
    opts = mdex_opts(ctx)
    {doc, ctx} = run_markdown_transforms(MDEx.parse_document!(text, opts), ctx)
    html = doc |> MDEx.to_html!(opts) |> normalize_themes()
    {html, collect_headings(html, ctx)}
  end

  # ---- document hooks ----

  defp run_document_hooks(ctx, nodes) do
    meta = Context.meta(ctx)
    Enum.reduce(ctx.document_hooks, ctx, fn module, ctx -> module.document(meta, nodes, ctx) end)
  end

  # Runs once the body is rendered, for contributions that depend on what the page
  # turned out to contain — a manifest cannot be built before that.
  defp run_finalize_hooks(ctx),
    do: Enum.reduce(ctx.finalize_hooks, ctx, fn module, ctx -> module.finalize(ctx) end)

  # Threads the comrak AST through every installed markdown transform, in registration
  # order, so a consumer can redefine how built-in constructs render.
  defp run_markdown_transforms(doc, ctx) do
    Enum.reduce(ctx.markdown_hooks, {doc, ctx}, fn module, {doc, ctx} ->
      module.transform_markdown(doc, ctx)
    end)
  end

  # ---- table of contents ----

  # Read the ids comrak actually generated rather than re-implementing its slugifier.
  defp collect_headings(html, ctx) do
    @heading_re
    |> Regex.scan(html)
    |> Enum.reduce(ctx, fn [_, level, id, inner], ctx ->
      Context.put_heading(ctx, String.to_integer(level), id, text_of(inner))
    end)
  end

  defp text_of(inner), do: @tag_re |> Regex.replace(inner, "") |> String.trim()

  defp language(lang) when lang in [nil, ""], do: "text"
  defp language(lang), do: lang
end
