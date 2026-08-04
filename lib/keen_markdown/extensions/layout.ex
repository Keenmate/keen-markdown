defmodule KeenMarkdown.Extensions.Layout do
  @moduledoc """
  Generic layout primitives: `:::columns`, `:::col` and the `:::showcase` preset.

  Layout is decoupled from content — a column is just a column. Widths are free ratios
  via CSS grid `fr` units, so `cols="80/20"` is a true 80/20 split rather than the
  nearest 12-grid approximation.

  `showcase` is only a preset over `columns`: the same grid plus section chrome and
  positional accent colours.

  Children that are not `:::col` are **not** dropped and do not become stray grid
  cells — they span the full row, so prose written between or above columns keeps its
  place in the source order.
  """

  use KeenMarkdown.Extension

  alias KeenMarkdown.{Context, HTML, Renderer}

  @accents ~w(blue green cyan)

  @impl true
  def directives, do: ~w(columns col showcase)

  @impl true
  def render({:directive, "columns", attrs, children}, ctx), do: grid(attrs, children, ctx, false)

  def render({:directive, "showcase", attrs, children}, ctx) do
    {grid, ctx} = grid(attrs, children, ctx, true)
    assigns = %{title: attrs["title"], subtitle: attrs["subtitle"], grid: grid}
    {Context.component(ctx, :showcase, assigns, &default_showcase/2), ctx}
  end

  def render({:directive, "col", attrs, children}, ctx),
    do: column(attrs, children, attrs["accent"], nil, ctx)

  # ---- grid ----

  defp grid(attrs, children, ctx, accents?) do
    columns = Enum.count(children, &col?/1)
    widths = col_widths(attrs["cols"], columns)

    {parts, ctx, _index} =
      Enum.reduce(children, {[], ctx, 0}, fn child, {acc, ctx, index} ->
        place(child, acc, ctx, index, accents?, widths)
      end)

    assigns = %{template: template(attrs["cols"], columns), body: Enum.reverse(parts)}
    {Context.component(ctx, :columns, assigns, &default_columns/2), ctx}
  end

  defp place({:directive, "col", attrs, children}, acc, ctx, index, accents?, widths) do
    accent = accent(attrs["accent"], index, accents?)
    {html, ctx} = column(attrs, children, accent, Enum.at(widths, index), ctx)
    {[html | acc], ctx, index + 1}
  end

  # Anything that is not a column spans the whole row instead of being silently
  # dropped (showcase used to) or shifting the grid (columns used to).
  defp place(node, acc, ctx, index, _accents?, _widths) do
    {html, ctx} = Renderer.render_nodes([node], ctx)
    span = Context.component(ctx, :span, %{body: html}, &default_span/2)
    {[span | acc], ctx, index}
  end

  # `width` is this column's share as an integer `{part, total}` pair (e.g. `{80, 100}` for the
  # first of `cols="80/20"`, `{1, 3}` for an equal third), or `nil` for a standalone `:::col`.
  # The engine default ignores it (the container's grid-template sizes columns); a profile can use
  # it to size each column itself — e.g. a flex/`pa-col` grid where the width lives on the column.
  defp column(attrs, children, accent, width, ctx) do
    {body, ctx} = Renderer.render_nodes(children, ctx)
    assigns = %{title: attrs["title"], accent: accent, width: width, body: body}
    {Context.component(ctx, :col, assigns, &default_col/2), ctx}
  end

  # ---- engine default structures (BEM `km-*`) — any replaceable via a profile ----

  defp default_columns(a, cls),
    do: [~s(<div class="#{cls.(:columns)}" style="grid-template-columns: #{a.template}">), a.body, "</div>"]

  defp default_span(a, cls), do: [~s(<div class="#{cls.(:span)}">), a.body, "</div>"]

  defp default_col(a, cls) do
    [~s(<div class="#{cls.(:col)}">), col_header(a.title, a.accent, cls),
     ~s(<div class="#{cls.(:col_body)}">), a.body, "</div></div>"]
  end

  defp default_showcase(a, cls) do
    [
      ~s(<section class="#{cls.(:showcase)}">),
      if(a.title, do: ~s(<h3 class="#{cls.(:showcase_title)}">#{HTML.esc(a.title)}</h3>), else: ""),
      if(a.subtitle, do: ~s(<p class="#{cls.(:showcase_subtitle)}">#{HTML.esc(a.subtitle)}</p>), else: ""),
      a.grid,
      "</section>"
    ]
  end

  defp col_header(nil, _accent, _cls), do: ""

  defp col_header(title, accent, cls) do
    base = cls.(:col_header)
    mod = if accent, do: " #{base}--#{HTML.esc(accent)}", else: ""
    ~s(<div class="#{base}#{mod}">#{HTML.esc(title)}</div>)
  end

  # An explicit accent= always wins; showcase then falls back to position.
  defp accent(explicit, _index, _accents?) when is_binary(explicit), do: explicit
  defp accent(_explicit, index, true), do: Enum.at(@accents, rem(index, length(@accents)))
  defp accent(_explicit, _index, false), do: nil

  defp col?({:directive, "col", _attrs, _children}), do: true
  defp col?(_node), do: false

  # "80/20" -> "80fr 20fr"; absent -> equal columns.
  defp template(nil, count), do: "repeat(#{max(count, 1)}, 1fr)"

  defp template(spec, _count) do
    spec
    |> String.split(~r{[/\s]+}, trim: true)
    |> Enum.map_join(" ", &"#{&1}fr")
  end

  # Per-column `{part, total}` shares, parsed from the same `cols` spec as `template/2`. Absent
  # spec -> equal `{1, count}` shares. Kept as integers so a profile can size columns exactly and
  # deterministically. `nil` count-guarded so a zero-column block doesn't divide by zero.
  defp col_widths(nil, count), do: List.duplicate({1, max(count, 1)}, count)

  defp col_widths(spec, _count) do
    parts = spec |> String.split(~r{[/\s]+}, trim: true) |> Enum.map(&to_int/1)
    total = Enum.sum(parts)
    Enum.map(parts, &{&1, total})
  end

  defp to_int(s) do
    case Integer.parse(s) do
      {n, _} -> n
      :error -> 1
    end
  end

  @doc "Accent colours assigned by position inside a `:::showcase`."
  def accents, do: @accents
end
