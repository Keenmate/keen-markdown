defmodule KeenMarkdown.Extensions.Mermaid do
  @moduledoc """
  Renders ` ```mermaid ` fences as diagrams.

  Demonstrates the **asset** half of the extension contract: the block emits markup
  into the body while registering the mermaid runtime as a keyed page asset. The key
  deduplicates, so a page with ten diagrams still loads the bundle once, and a page
  with none loads nothing at all.
  """

  use KeenMarkdown.Extension

  alias KeenMarkdown.{Context, HTML}

  @version "11"
  @asset_key "mermaid"

  @impl true
  def fences, do: ["mermaid"]

  @impl true
  def render({:fence, _lang, _flags, code}, ctx) do
    {~s(<pre class="mermaid">#{HTML.esc(code)}</pre>), Context.put_asset(ctx, @asset_key, :footer, runtime())}
  end

  # A diagram laid out while hidden (a closed <details>, an inactive tab, a conditional branch that
  # doesn't apply) measures zero and renders broken, and mermaid never redraws it. So each diagram
  # renders the first time it has a box: a ResizeObserver reports every element once at start and
  # again when it goes from `display: none` to shown.
  defp runtime do
    """
    <script type="module">
    import mermaid from "https://cdn.jsdelivr.net/npm/mermaid@#{@version}/dist/mermaid.esm.min.mjs";
    mermaid.initialize({ startOnLoad: false });
    const ro = new ResizeObserver((entries) => {
      const nodes = entries.filter((e) => e.contentRect.width > 0).map((e) => e.target);
      if (!nodes.length) return;
      nodes.forEach((el) => ro.unobserve(el));
      mermaid.run({ nodes });
    });
    document.querySelectorAll("pre.mermaid").forEach((el) => ro.observe(el));
    </script>
    """
  end
end
