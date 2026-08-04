defmodule KeenMarkdown.ExtensionTest do
  use ExUnit.Case, async: true

  alias KeenMarkdown.{Context, DirectiveParser, Output, Renderer}

  defmodule Stub do
    @moduledoc "A third-party extension, standing in for anything installed by a host."

    use KeenMarkdown.Extension

    alias KeenMarkdown.Context

    @impl true
    def directives, do: ["stub"]

    @impl true
    def fences, do: ["stub"]

    @impl true
    def render({:directive, "stub", _attrs, children}, ctx) do
      {inner, ctx} = Renderer.render_nodes(children, ctx)
      {["<div class=\"stub\">", inner, "</div>"], with_asset(ctx)}
    end

    def render({:fence, _lang, _flags, code}, ctx) do
      {"<pre class=\"stub\">#{code}</pre>", with_asset(ctx)}
    end

    @impl true
    def document(meta, _tree, ctx),
      do: Context.put_head(ctx, ~s(<meta name="stub-title" content="#{meta["title"]}" />))

    defp with_asset(ctx),
      do: Context.put_asset(ctx, "stub-runtime", :footer, "<script>stub()</script>")
  end

  defp render(source, opts), do: source |> DirectiveParser.parse() |> Renderer.render(opts)

  describe "registration" do
    test "an extension can claim a directive" do
      out = render(":::stub\nHELLO\n:::\n", extensions: [Stub])

      assert Output.body_html(out) =~ ~s(<div class="stub">)
      assert Output.body_html(out) =~ "HELLO"
    end

    test "an extension can claim a fence language" do
      out = render("```stub\nCODE\n```\n", extensions: [Stub])

      assert Output.body_html(out) =~ ~s(<pre class="stub">CODE</pre>)
    end

    test "a fence flag wins over the language" do
      ctx = Context.new(extensions: [Stub, KeenMarkdown.Extensions.Mermaid])

      # `stub` matches as a flag; `mermaid` only as a language, so the flag wins.
      assert Context.fence_handler(ctx, ["stub"], "mermaid") == Stub
      assert Context.fence_handler(ctx, [], "mermaid") == KeenMarkdown.Extensions.Mermaid
      assert Context.fence_handler(ctx, [], "js") == nil
    end

    test "passing :extensions replaces the built-ins, so unclaimed directives fall back" do
      out = render(":::card\nKEEP\n:::\n", extensions: [Stub])

      assert Output.body_html(out) =~ "KEEP"
      assert Output.body_html(out) =~ "km-directive--card"
      refute Output.body_html(out) =~ "km-card__body"
    end
  end

  describe "page regions" do
    test "a document hook contributes to the head without rendering a block" do
      out = render("text\n", extensions: [Stub], meta: %{"title" => "T"})

      assert Output.head_html(out) =~ ~s(<meta name="stub-title" content="T" />)
    end

    test "assets deduplicate by key across repeated use" do
      out = render("```stub\na\n```\n```stub\nb\n```\n```stub\nc\n```\n", extensions: [Stub])

      assert length(out.assets) == 1
      assert out.footer |> IO.iodata_to_binary() |> String.split("stub()") |> length() == 2
    end

    test "assets lead their region so runtimes precede the scripts that use them" do
      out = render("```stub\na\n```\n", extensions: [Stub])
      footer = Output.footer_html(out)

      assert footer =~ "stub()"
      assert out.assets == [%{key: "stub-runtime", region: :footer, html: "<script>stub()</script>"}]
    end
  end

  describe "mermaid" do
    test "renders a diagram and registers its runtime once per page" do
      out =
        render("```mermaid\ngraph TD\n```\n```mermaid\ngraph LR\n```\n",
          extensions: [KeenMarkdown.Extensions.Mermaid]
        )

      assert Output.body_html(out) =~ ~s(<pre class="mermaid">graph TD</pre>)
      assert Output.body_html(out) =~ ~s(<pre class="mermaid">graph LR</pre>)

      runtime_loads = Output.footer_html(out) |> String.split("mermaid.esm.min.mjs") |> length()
      assert runtime_loads == 2, "expected the mermaid runtime exactly once"
    end

    test "loads nothing when the page has no diagram" do
      out = render("just text\n", extensions: [KeenMarkdown.Extensions.Mermaid])

      assert Output.footer_html(out) == ""
      assert out.assets == []
    end
  end

  describe "open graph" do
    test "builds tags from front matter and skips absent values" do
      out =
        render("text\n",
          extensions: [KeenMarkdown.Extensions.OpenGraph],
          meta: %{"title" => "Form Integration", "description" => "Live demos"}
        )

      head = Output.head_html(out)

      assert head =~ ~s(<meta property="og:title" content="Form Integration" />)
      assert head =~ ~s(<meta property="og:description" content="Live demos" />)
      assert head =~ ~s(<meta property="twitter:card" content="summary" />)
      refute head =~ "og:image"
    end

    test "escapes metadata" do
      out =
        render("text\n",
          extensions: [KeenMarkdown.Extensions.OpenGraph],
          meta: %{"title" => ~s("quoted" & <tagged>)}
        )

      assert Output.head_html(out) =~ "&quot;quoted&quot; &amp; &lt;tagged&gt;"
    end
  end
end
