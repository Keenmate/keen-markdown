defmodule KeenMarkdown.Extensions.Example do
  @moduledoc """
  The `example` fence role: highlighted, copyable source that is **not** executed.

      ```elixir example
      def hello, do: :world
      ```

  This is the generic half of "demo-ness on the fence". Live-mounting roles like
  `demo`/`run` are the concern of a host that actually runs components, and ship as
  separate extensions; `example` is just source a reader can copy, useful to any
  content site.

  The block is wrapped in `kd-code kd-example` so a host stylesheet can add a copy
  affordance. It matches the renderer's own fallback for a plain fence, but claiming
  the `example` flag makes the intent explicit and keeps it distinguishable.
  """

  use KeenMarkdown.Extension

  alias KeenMarkdown.{Context, Renderer}

  @impl true
  def fences, do: ["example"]

  @impl true
  def render({:fence, lang, _flags, code}, ctx) do
    highlighted = Renderer.highlight(code, lang, ctx)
    {Context.component(ctx, :example, %{code: highlighted}, &default_example/2), ctx}
  end

  defp default_example(a, cls),
    do: [~s(<div class="#{cls.(:code)} #{cls.(:code_example)}">), a.code, "</div>"]
end
