defmodule KeenMarkdown.RendererTest do
  use ExUnit.Case, async: true

  alias KeenMarkdown.{DirectiveParser, Output, Renderer}

  defp render(source, opts \\ []), do: source |> DirectiveParser.parse() |> Renderer.render(opts)
  defp body(source, opts \\ []), do: source |> render(opts) |> Output.body_html()

  describe "columns" do
    test "turns a cols ratio into free-form grid tracks" do
      assert body(":::columns{cols=\"80/20\"}\n:::col\na\n:::\n:::col\nb\n:::\n:::\n") =~
               "grid-template-columns: 80fr 20fr"
    end

    test "defaults to equal tracks sized by the number of columns" do
      assert body(":::columns\n:::col\na\n:::\n:::col\nb\n:::\n:::\n") =~
               "grid-template-columns: repeat(2, 1fr)"
    end

    # Regression: stray prose used to render as an unlabelled grid cell, silently
    # shifting every column one track to the right.
    test "keeps non-column children and spans them across the row" do
      html = body(":::columns\nSTRAY\n:::col\na\n:::\n:::\n")

      assert html =~ "STRAY"
      assert html =~ "km-columns__span"
      # One real column, so the grid stays a single track.
      assert html =~ "grid-template-columns: repeat(1, 1fr)"
    end

    test "assigns no accent by default" do
      refute body(":::columns\n:::col{title=A}\na\n:::\n:::\n") =~ "km-col__header--"
    end
  end

  describe "showcase" do
    # Regression: showcase rendered only its :::col children, so anything else the
    # author wrote inside the block vanished from the page with no warning.
    test "keeps prose written directly inside the block" do
      html = body(":::showcase\nINSIDE_SHOWCASE\n:::col\na\n:::\n:::\n")

      assert html =~ "INSIDE_SHOWCASE"
    end

    test "assigns accents by column position" do
      html = body(":::showcase\n:::col{title=A}\na\n:::\n:::col{title=B}\nb\n:::\n:::col{title=C}\nc\n:::\n:::\n")

      assert html =~ "km-col__header--blue"
      assert html =~ "km-col__header--green"
      assert html =~ "km-col__header--cyan"
    end

    test "an explicit accent overrides the positional one" do
      html = body(":::showcase\n:::col{title=A accent=cyan}\na\n:::\n:::\n")

      assert html =~ "km-col__header--cyan"
      refute html =~ "km-col__header--blue"
    end

    test "renders title and subtitle chrome" do
      html = body(~s(:::showcase{title="T" subtitle="S"}\n:::col\na\n:::\n:::\n))

      assert html =~ ~s(<h3 class="km-showcase__title">T</h3>)
      assert html =~ ~s(<p class="km-showcase__subtitle">S</p>)
    end

    test "escapes chrome text" do
      assert body(~s(:::showcase{title="<script>"}\n:::col\na\n:::\n:::\n)) =~ "&lt;script&gt;"
    end
  end

  describe "markdown" do
    # Content is trusted (it is authored, not user input), so prose may use inline HTML.
    test "preserves inline HTML in prose" do
      assert body("Press <kbd>Esc</kbd> to close.\n") =~ "<kbd>Esc</kbd>"
    end

    test "renders GFM tables" do
      assert body("| a | b |\n| --- | --- |\n| 1 | 2 |\n") =~ "<table>"
    end

    test "gives headings ids and collects them into a table of contents" do
      out = render("# Top\n\n## Value formats\n")

      assert Output.body_html(out) =~ ~s(id="value-formats")
      assert [%{level: 1, id: "top", text: "Top"}, %{level: 2, id: "value-formats", text: "Value formats"}] = out.toc
    end
  end

  describe "code" do
    test "highlights a plain fence server-side with inline styles" do
      html = body("```js\nlet a = 1\n```\n")

      assert html =~ ~s(<div class="km-code">)
      assert html =~ "style=\"color:"
      refute html =~ "highlight.js"
    end

    test "dual-theme highlighting follows color-scheme via light-dark()" do
      html = body("```js\nlet a = 1\n```\n")
      assert html =~ "lumis-themes"
      assert html =~ "color: light-dark("
      assert html =~ "background-color: light-dark("
    end

    test "highlighting is byte-deterministic (theme class order normalized)" do
      # Lumis' multi-themes formatter emits the theme identifiers in a non-deterministic order;
      # rendering must be stable (content-hash dedup), so many renders must be byte-identical.
      src = "```js\nlet a = 1\n```\n\n```html\n<b>x</b>\n```\n"
      outputs = for _ <- 1..25, into: MapSet.new(), do: body(src)
      assert MapSet.size(outputs) == 1
      assert Enum.at(outputs, 0) =~ ~s(lumis-themes dark light)
    end

    test "highlights an unlabelled fence without crashing" do
      assert body("```\nplain\n```\n") =~ "plain"
    end

    test "an example fence is highlighted, marked, and not executed" do
      out = render("```js example\nlet a = 1\n```\n")

      assert Output.body_html(out) =~ ~s(<div class="km-code km-code--example">)
      assert Output.footer_html(out) == ""
    end
  end

  describe "unknown directives" do
    test "keep their children rather than dropping the block" do
      html = body(":::totally-unknown\nKEEP_ME\n:::\n")

      assert html =~ "KEEP_ME"
      assert html =~ "km-directive--totally-unknown"
    end
  end
end
