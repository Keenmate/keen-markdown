defmodule KeenMarkdown.MarkdownTransformTest do
  use ExUnit.Case, async: true

  alias KeenMarkdown.{DirectiveParser, Output, Renderer}

  # A consumer extension that redefines the base `##` construct: headings render as
  # `<div class="header-N">…</div>` instead of `<hN>`. This reaches comrak's AST, which
  # the `:::` directive / fence layers never expose.
  defmodule DivHeaders do
    use KeenMarkdown.Extension

    @impl true
    def transform_markdown(doc, ctx) do
      doc =
        MDEx.traverse_and_update(doc, fn
          %MDEx.Heading{level: level, nodes: nodes} ->
            inner = MDEx.to_html!(%MDEx.Document{nodes: nodes})
            %MDEx.HtmlBlock{literal: ~s(<div class="header-#{level}">#{inner}</div>)}

          node ->
            node
        end)

      {doc, ctx}
    end
  end

  defp body(source, extensions),
    do: source |> DirectiveParser.parse() |> Renderer.render(extensions: extensions) |> Output.body_html()

  test "without the transform, ## renders as a normal heading" do
    html = body("## Hello **world**\n", [])

    assert html =~ "<h2"
    assert html =~ "<strong>world</strong>"
    refute html =~ ~s(<div class="header-2">)
  end

  test "the transform redefines ## as <div class=\"header-2\"> while keeping inline markdown" do
    html = body("## Hello **world**\n", [DivHeaders])

    assert html =~ ~s(<div class="header-2">Hello <strong>world</strong></div>)
    refute html =~ "<h2"
  end

  test "base markdown around a redefined construct is untouched" do
    html = body("## Title\n\nsome *text* and a [link](/x)\n", [DivHeaders])

    assert html =~ ~s(<div class="header-2">Title</div>)
    assert html =~ "<em>text</em>"
    assert html =~ ~s(<a href="/x">link</a>)
  end

  test "the transform also applies to prose inside a directive's children" do
    # Layout renders :::col children through the same renderer, so the hook reaches them.
    html = body(":::card\n### Boxed\n:::\n", [KeenMarkdown.Extensions.Blocks, DivHeaders])

    assert html =~ "km-card"
    assert html =~ ~s(<div class="header-3">Boxed</div>)
  end
end
