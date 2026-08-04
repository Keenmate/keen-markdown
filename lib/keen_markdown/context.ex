defmodule KeenMarkdown.Context do
  @moduledoc """
  Per-render state threaded through the renderer.

  Holds the resolved extension registry, the accumulating `KeenMarkdown.Output` and
  the demo/run pairing counters. It is built fresh per `render` call from an explicit
  argument that falls back to app config — never a mutable global.

  Ids come from a plain per-document counter (`kd-demo-1`, `kd-demo-2`, …) and **not**
  `System.unique_integer/1`, so rendering the same document twice produces
  byte-identical HTML. That keeps content-hash dedup on upload viable; ids that
  changed per render would defeat hashing.
  """

  alias KeenMarkdown.{Context, Output, Profile}

  @default_extensions [
    KeenMarkdown.Extensions.Layout,
    KeenMarkdown.Extensions.Blocks,
    KeenMarkdown.Extensions.Code,
    KeenMarkdown.Extensions.Example,
    KeenMarkdown.Extensions.Mermaid,
    KeenMarkdown.Extensions.OpenGraph
  ]

  @default_theme "github_light"
  @default_dark_theme "github_dark"

  @type t :: %__MODULE__{
          directives: %{String.t() => module()},
          fences: %{String.t() => module()},
          document_hooks: [module()],
          finalize_hooks: [module()],
          markdown_hooks: [module()],
          out: Output.t(),
          counters: %{String.t() => non_neg_integer()},
          last_demo: String.t() | nil,
          private: map(),
          theme: String.t(),
          dark_theme: String.t(),
          profile: Profile.t()
        }

  defstruct directives: %{},
            fences: %{},
            document_hooks: [],
            finalize_hooks: [],
            markdown_hooks: [],
            out: %Output{},
            counters: %{},
            last_demo: nil,
            private: %{},
            theme: @default_theme,
            dark_theme: @default_dark_theme,
            profile: nil

  @doc """
  Build a context.

  Options:

    * `:extensions` — modules to install. Defaults to `config :keen_markdown, :extensions`,
      then to the built-in generic set. Passing the option replaces the list wholesale,
      so a built-in can be switched off.
    * `:meta` — front matter, carried on the output.
    * `:theme` — Lumis highlight theme for **light** mode (default `"github_light"`).
    * `:dark_theme` — Lumis highlight theme for **dark** mode (default `"github_dark"`). Code is
      highlighted once with both, via `light-dark()`, so it follows the page's `color-scheme`.
    * `:profile` — a `KeenMarkdown.Profile` (or overrides / module); the markup vocabulary.
      Defaults to `config :keen_markdown, :profile`, then the built-in BEM `km-*` default.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    extensions = Keyword.get_lazy(opts, :extensions, &configured_extensions/0)
    meta = Keyword.get(opts, :meta, %{})

    %Context{
      directives: index_by(extensions, :directives),
      fences: index_by(extensions, :fences),
      document_hooks: Enum.filter(extensions, &exports?(&1, :document, 3)),
      finalize_hooks: Enum.filter(extensions, &exports?(&1, :finalize, 1)),
      markdown_hooks: Enum.filter(extensions, &exports?(&1, :transform_markdown, 2)),
      out: Output.new(meta),
      theme: Keyword.get(opts, :theme, @default_theme),
      dark_theme: Keyword.get(opts, :dark_theme, @default_dark_theme),
      profile: Profile.resolve(opts)
    }
  end

  @doc "Extensions the host application installed, or the built-in generic set."
  @spec configured_extensions() :: [module()]
  def configured_extensions,
    do: Application.get_env(:keen_markdown, :extensions, @default_extensions)

  @doc "The built-in generic extension set, for tests and for config to build on."
  @spec default_extensions() :: [module()]
  def default_extensions, do: @default_extensions

  @doc "Directive names the given extensions capture as raw (verbatim) bodies."
  @spec raw_directives([module()]) :: [String.t()]
  def raw_directives(extensions) do
    for module <- extensions,
        exports?(module, :raw_directives, 0),
        name <- apply(module, :raw_directives, []),
        do: name
  end

  @doc "Extension registered for a `:::name` directive, or `nil`."
  @spec directive_handler(t(), String.t()) :: module() | nil
  def directive_handler(%Context{directives: directives}, name), do: Map.get(directives, name)

  @doc """
  Extension registered for a fence.

  Flags win over the language, so ` ```js run ` reaches the demo extension while a
  plain ` ```js ` falls through to ordinary highlighting.
  """
  @spec fence_handler(t(), [String.t()], String.t()) :: module() | nil
  def fence_handler(%Context{fences: fences}, flags, lang) do
    Enum.find_value(flags, fn flag -> Map.get(fences, flag) end) || Map.get(fences, lang)
  end

  # ---- presentation profile (markup vocabulary) ----

  @doc "The class string for a slot under the active profile (`:card` → `\"km-card\"` by default)."
  @spec class(t(), atom()) :: String.t()
  def class(%Context{profile: profile}, slot), do: Profile.class(profile, slot)

  @doc """
  Render a semantic slot through the active profile.

  Extensions render their children, then hand the resulting `assigns` here with the engine's
  own `default_structure`. A Level-2 profile override for the slot takes over the markup;
  otherwise the default runs with a `cls` closure so Level-1 class overrides apply. See
  `KeenMarkdown.Profile`.
  """
  @spec component(t(), atom(), map(), Profile.structure()) :: iodata()
  def component(%Context{profile: profile}, slot, assigns, default_structure),
    do: Profile.component(profile, slot, assigns, default_structure)

  @doc """
  Options for `Lumis.highlight!/2`.

  Uses the **multi-themes** formatter: every token (and the block background) is emitted once as a
  `light-dark(<light>, <dark>)` colour, so the code follows the page's CSS `color-scheme` — no
  client JS, no re-highlight, no doubled markup. A consumer that toggles dark mode just needs
  `color-scheme: dark` in scope (which a `.pa-mode-dark` class typically sets).
  """
  @spec lumis_opts(t(), String.t() | nil) :: keyword()
  def lumis_opts(%Context{theme: light, dark_theme: dark}, language),
    do: [formatter: multi_themes_formatter(light, dark, language)]

  @doc "The Lumis dual-theme formatter tuple (light/dark via `light-dark()`)."
  @spec multi_themes_formatter(String.t(), String.t(), String.t() | nil) :: tuple()
  def multi_themes_formatter(light, dark, language \\ nil) do
    opts = [themes: [light: light, dark: dark], default_theme: "light-dark()"]
    opts = if language, do: [{:language, language} | opts], else: opts
    {:html_multi_themes, opts}
  end

  # ---- output delegation (keeps extensions from reaching into ctx.out) ----

  @doc "Append body markup."
  @spec put_body(t(), iodata()) :: t()
  def put_body(%Context{} = ctx, html), do: %{ctx | out: Output.put_body(ctx.out, html)}

  @doc "Append a `<head>` contribution."
  @spec put_head(t(), iodata()) :: t()
  def put_head(%Context{} = ctx, html), do: %{ctx | out: Output.put_head(ctx.out, html)}

  @doc "Append an end-of-`<body>` contribution."
  @spec put_footer(t(), iodata()) :: t()
  def put_footer(%Context{} = ctx, html), do: %{ctx | out: Output.put_footer(ctx.out, html)}

  @doc "Register a keyed, deduplicated page asset."
  @spec put_asset(t(), String.t(), Output.region(), iodata()) :: t()
  def put_asset(%Context{} = ctx, key, region, html),
    do: %{ctx | out: Output.put_asset(ctx.out, key, region, html)}

  @doc "Record a heading for the table of contents."
  @spec put_heading(t(), pos_integer(), String.t(), String.t()) :: t()
  def put_heading(%Context{} = ctx, level, id, text),
    do: %{ctx | out: Output.put_heading(ctx.out, level, id, text)}

  @doc "Front matter for the document being rendered."
  @spec meta(t()) :: map()
  def meta(%Context{out: %Output{meta: meta}}), do: meta

  @doc """
  Store extension-private state, keyed by the extension's own module.

  This is how an extension remembers something across blocks — which islands the page
  mounted, say — without reaching for process state.
  """
  @spec put_private(t(), module(), term()) :: t()
  def put_private(%Context{private: private} = ctx, module, value),
    do: %{ctx | private: Map.put(private, module, value)}

  @doc "Read extension-private state, or `default` if the extension stored nothing."
  @spec get_private(t(), module(), term()) :: term()
  def get_private(%Context{private: private}, module, default \\ nil),
    do: Map.get(private, module, default)

  # ---- demo / run pairing ----

  @doc """
  Allocate the next deterministic id under `prefix` — `kd-demo-1`, `kd-app-1`, ….

  Counters are per document, so the same source always yields the same ids.
  """
  @spec next_id(t(), String.t()) :: {String.t(), t()}
  def next_id(%Context{counters: counters} = ctx, prefix) do
    count = Map.get(counters, prefix, 0) + 1
    {"#{prefix}-#{count}", %{ctx | counters: Map.put(counters, prefix, count)}}
  end

  @doc """
  Allocate the next demo id and remember it as the current demo.

  A following `run` fence binds to it via `last_demo/1`. Depth-first render order is
  document order, so "the last demo seen" is the demo the author wrote it under.
  """
  @spec next_demo_id(t()) :: {String.t(), t()}
  def next_demo_id(ctx) do
    {id, ctx} = next_id(ctx, "kd-demo")
    {id, %{ctx | last_demo: id}}
  end

  @doc "Id of the most recently rendered demo, or `nil` if none precedes this point."
  @spec last_demo(t()) :: String.t() | nil
  def last_demo(%Context{last_demo: last}), do: last

  @doc "Flip the accumulated output into source order."
  @spec finalize(t()) :: Output.t()
  def finalize(%Context{out: out}), do: Output.finalize(out)

  # ---- registry building ----

  defp index_by(extensions, callback) do
    for module <- extensions,
        exports?(module, callback, 0),
        key <- apply(module, callback, []),
        into: %{} do
      {key, module}
    end
  end

  defp exports?(module, function, arity) do
    Code.ensure_loaded?(module) and function_exported?(module, function, arity)
  end
end
