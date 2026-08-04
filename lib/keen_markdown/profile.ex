defmodule KeenMarkdown.Profile do
  @moduledoc """
  A **presentation profile** — how the generic vocabulary is turned into concrete markup.

  keen_markdown is a generic parser *and* generator: the parse tree is presentation-free,
  and the shipped generic extensions (`:::card`, `:::columns`, …) render it to HTML. A
  profile is what lets a consumer swap the *vocabulary* that rendering produces, so
  keen-docs, cafeindustrial.cz and a pure-admin page can each get their own classes/markup
  from the same document. The engine owns a **default**, never a mandate.

  Two levels of override, both optional:

    * **Level 1 — class map.** `classes` maps a slot (`:card`, `:card_header`, …) to a class
      string. Same structure as the engine default, different names. Cheapest — a rebrand.
    * **Level 2 — structure.** `components` maps a slot to a function that renders the *whole*
      markup for it — a different element, BEM structure, a HEEx component tag, anything. Used
      when the class map isn't enough (e.g. pure-admin's `.pa-card__header` DOM).

  The built-in default is BEM `km-*` (`km-card`, `km-card__header`, `km-callout--warning`, …).
  A modifier is the base class + `--<value>`; the default structures build those inline, so a
  Level-1 consumer inherits the BEM `--` convention (reach for Level 2 to change it).

  ## Setting a profile — precedence: per-render ▸ config ▸ built-in default

      # 2. host config (once)
      config :keen_markdown, :profile, MyApp.Markup      # a module exporting profile/0
      config :keen_markdown, :profile, %KeenMarkdown.Profile{classes: %{card: "pa-card"}}

      # 3. per render (multi-tenant: one app, many sites)
      KeenMarkdown.render(source, profile: MyApp.Markup.profile())

  ## Examples

      # Level 1 — rename only:
      %KeenMarkdown.Profile{classes: %{card: "pa-card", card_header: "pa-card-head"}}

      # Level 2 — own structure (BEM the class map couldn't express):
      %KeenMarkdown.Profile{
        components: %{
          card: fn a, _cls ->
            ["<article class=\\"pa-card\\">",
             (if a.title, do: ["<header class=\\"pa-card__header\\">", KeenMarkdown.HTML.esc(a.title), "</header>"], else: ""),
             "<div class=\\"pa-card__body\\">", a.body, "</div></article>"]
          end
        }
      }

  Overrides are merged over the default, so a partial `classes`/`components` map only changes
  what it names; every other slot keeps the `km-*` default.
  """

  defstruct classes: %{}, components: %{}

  @typedoc "A slot -> class-string map."
  @type classes :: %{atom() => String.t()}

  @typedoc "`(assigns, cls) -> iodata` — renders a slot's whole markup. `cls.(slot)` looks up a class."
  @type structure :: (map(), (atom() -> String.t()) -> iodata())

  @type t :: %__MODULE__{classes: classes(), components: %{atom() => structure()}}

  # The engine's default vocabulary: BEM `km-*`. Slot -> base class; modifiers are built as
  # `base <> "--" <> value` by the extensions' default structures.
  @default_classes %{
    card: "km-card",
    card_header: "km-card__header",
    card_body: "km-card__body",
    callout: "km-callout",
    callout_title: "km-callout__title",
    callout_body: "km-callout__body",
    columns: "km-columns",
    span: "km-columns__span",
    col: "km-col",
    col_header: "km-col__header",
    col_body: "km-col__body",
    showcase: "km-showcase",
    showcase_title: "km-showcase__title",
    showcase_subtitle: "km-showcase__subtitle",
    code: "km-code",
    code_example: "km-code--example",
    directive: "km-directive"
  }

  @doc "The built-in default profile — BEM `km-*` classes, engine default structures."
  @spec default() :: t()
  def default, do: %__MODULE__{classes: @default_classes, components: %{}}

  @doc "The built-in default class map, exposed for consumers building on it."
  @spec default_classes() :: classes()
  def default_classes, do: @default_classes

  @doc """
  Resolve the active profile from render options, then app config, then the built-in default.

  Accepts a `%Profile{}`, a keyword/map with `:classes`/`:components`, or a module exporting
  `profile/0`. Class/component overrides are merged over the default so partial maps work.
  """
  @spec resolve(keyword()) :: t()
  def resolve(opts) do
    (Keyword.get(opts, :profile) || Application.get_env(:keen_markdown, :profile))
    |> normalize()
  end

  defp normalize(nil), do: default()
  defp normalize(%__MODULE__{} = p), do: merge_over_default(p)
  defp normalize(module) when is_atom(module), do: normalize(module.profile())

  defp normalize(overrides) when is_list(overrides) or is_map(overrides) do
    map = Map.new(overrides)

    normalize(%__MODULE__{
      classes: Map.get(map, :classes, %{}),
      components: Map.get(map, :components, %{})
    })
  end

  defp merge_over_default(%__MODULE__{classes: classes, components: components}) do
    %__MODULE__{
      classes: Map.merge(@default_classes, atomize(classes)),
      components: atomize(components)
    }
  end

  defp atomize(map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {k, v}
      {k, v} when is_binary(k) -> {String.to_atom(k), v}
    end)
  end

  @doc "The class string for a slot — the profile's override, else the `km-*` default."
  @spec class(t(), atom()) :: String.t()
  def class(%__MODULE__{classes: classes}, slot),
    do: Map.get(classes, slot, "km-#{slot}")

  @doc """
  Render a slot. If the profile registered a Level-2 structure for it, that owns the markup;
  otherwise `default_structure` runs with a class-lookup closure (Level-1 classes apply).
  """
  @spec component(t(), atom(), map(), structure()) :: iodata()
  def component(%__MODULE__{components: components} = profile, slot, assigns, default_structure) do
    cls = fn s -> class(profile, s) end

    case Map.get(components, slot) do
      fun when is_function(fun, 2) -> fun.(assigns, cls)
      _ -> default_structure.(assigns, cls)
    end
  end
end
