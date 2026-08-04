defmodule KeenMarkdown.ProfileTest do
  use ExUnit.Case, async: true

  alias KeenMarkdown.{DirectiveParser, HTML, Output, Profile, Renderer}

  defp body(source, opts \\ []),
    do: source |> DirectiveParser.parse() |> Renderer.render(opts) |> Output.body_html()

  @card ":::card{title=Hi}\nbody\n:::\n"

  describe "default profile" do
    test "emits the built-in BEM km-* vocabulary" do
      html = body(@card)
      assert html =~ ~s(<div class="km-card">)
      assert html =~ ~s(<div class="km-card__header">Hi</div>)
      assert html =~ ~s(<div class="km-card__body">)
    end
  end

  describe "level 1 — class map" do
    test "swaps class names, keeps the default structure" do
      profile = %Profile{classes: %{card: "x-card", card_header: "x-head", card_body: "x-body"}}
      html = body(@card, profile: profile)

      assert html =~ ~s(<div class="x-card">)
      assert html =~ ~s(<div class="x-head">Hi</div>)
      assert html =~ ~s(<div class="x-body">)
      refute html =~ "km-card"
    end

    test "a partial override only changes what it names; the rest stay km-*" do
      html = body(@card, profile: %Profile{classes: %{card: "x-card"}})

      assert html =~ ~s(<div class="x-card">)
      assert html =~ ~s(<div class="km-card__header">Hi</div>)
      assert html =~ ~s(<div class="km-card__body">)
    end

    test "string keys in the class map are accepted" do
      html = body(@card, profile: %{classes: %{"card" => "y-card"}})
      assert html =~ ~s(<div class="y-card">)
    end
  end

  describe "level 2 — structure" do
    test "replaces the whole markup for a slot" do
      card = fn a, _cls ->
        ["<article class=\"pa-card\">",
         if(a.title, do: ["<header class=\"pa-card__header\">", HTML.esc(a.title), "</header>"], else: ""),
         "<div class=\"pa-card__body\">", a.body, "</div></article>"]
      end

      html = body(@card, profile: %Profile{components: %{card: card}})

      assert html =~ ~s(<article class="pa-card">)
      assert html =~ ~s(<header class="pa-card__header">Hi</header>)
      refute html =~ "km-card"
      refute html =~ "<div class=\"km-card__body\">"
    end

    test "an untouched slot still uses the default while another is overridden" do
      profile = %Profile{components: %{card: fn a, _ -> ["<article>", a.body, "</article>"] end}}
      html = body(@card <> "\n:::callout\nnote\n:::\n", profile: profile)

      assert html =~ "<article>"
      # callout was not overridden, so it keeps the km-* default
      assert html =~ ~s(<div class="km-callout km-callout--info">)
    end
  end

  describe "resolve/1" do
    test "defaults to the built-in km-* profile" do
      assert Profile.resolve([]) == Profile.default()
    end

    test "a per-render :profile wins and merges over the default" do
      resolved = Profile.resolve(profile: %Profile{classes: %{card: "z-card"}})
      assert Profile.class(resolved, :card) == "z-card"
      assert Profile.class(resolved, :card_body) == "km-card__body"
    end
  end
end
