defmodule KeenMarkdown.Extensions.Blocks do
  @moduledoc """
  Boxed content blocks: `:::card{title=…}` and `:::callout{type=… title=…}`.

  A card is the chrome-bearing counterpart to `:::col` and may sit inside a column.
  Callout types are `info` (default), `warning` and `danger`.
  """

  use KeenMarkdown.Extension

  alias KeenMarkdown.{Context, HTML, Renderer}

  @impl true
  def directives, do: ~w(card callout)

  @impl true
  def render({:directive, "card", attrs, children}, ctx) do
    {body, ctx} = Renderer.render_nodes(children, ctx)
    {Context.component(ctx, :card, %{title: attrs["title"], body: body}, &default_card/2), ctx}
  end

  def render({:directive, "callout", attrs, children}, ctx) do
    {body, ctx} = Renderer.render_nodes(children, ctx)
    assigns = %{title: attrs["title"], body: body, type: attrs["type"] || "info"}
    {Context.component(ctx, :callout, assigns, &default_callout/2), ctx}
  end

  # Engine default structures (BEM `km-*`). A profile can replace either wholesale.
  defp default_card(a, cls) do
    [~s(<div class="#{cls.(:card)}">), title(a.title, cls.(:card_header)),
     ~s(<div class="#{cls.(:card_body)}">), a.body, "</div></div>"]
  end

  defp default_callout(a, cls) do
    base = cls.(:callout)

    [~s(<div class="#{base} #{base}--#{HTML.esc(a.type)}">),
     title(a.title, cls.(:callout_title)), ~s(<div class="#{cls.(:callout_body)}">), a.body,
     "</div></div>"]
  end

  defp title(nil, _class), do: ""
  defp title(text, class), do: ~s(<div class="#{class}">#{HTML.esc(text)}</div>)
end
