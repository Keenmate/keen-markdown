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

  # The runtime, host-agnostic (it knows nothing of the consumer's CSS or theme switch):
  #
  # * A diagram laid out while hidden (a closed <details>, an inactive tab, a conditional branch that
  #   doesn't apply) measures zero and renders broken, and mermaid never redraws it. So each diagram
  #   renders the first time it has a box: a ResizeObserver reports every element once at start and
  #   again when it goes from `display: none` to shown.
  # * Mermaid's default theme draws dark edges and light nodes — invisible edges on a dark page. Each
  #   diagram gets mermaid's `dark` or `default` theme from the background it actually sits on (the
  #   nearest opaque one, normalised through a canvas so any CSS colour syntax works), and is redrawn
  #   from its kept source when that flips — a light/dark switch shows up as an attribute change on
  #   <html> or <body>.
  defp runtime do
    """
    <script type="module">
    import mermaid from "https://cdn.jsdelivr.net/npm/mermaid@#{@version}/dist/mermaid.esm.min.mjs";
    // Off before window `load`: mermaid's own start-on-load would draw every diagram, hidden ones too.
    mermaid.startOnLoad = false;
    mermaid.initialize({ startOnLoad: false });
    const diagrams = [...document.querySelectorAll("pre.mermaid")];
    diagrams.forEach((el) => { el.dataset.mermaidSource = el.textContent; });
    const paint = document.createElement("canvas").getContext("2d", { willReadFrequently: true });
    const rgba = (color) => { paint.clearRect(0, 0, 1, 1); paint.fillStyle = color; paint.fillRect(0, 0, 1, 1); return paint.getImageData(0, 0, 1, 1).data; };
    const isDark = (el) => {
      for (let n = el; n; n = n.parentElement) {
        const [r, g, b, a] = rgba(getComputedStyle(n).backgroundColor);
        if (a > 0) return 0.299 * r + 0.587 * g + 0.114 * b < 128;
      }
      return false;
    };
    let queue = Promise.resolve();
    const draw = (els) => {
      queue = queue.then(async () => {
        for (const dark of [false, true]) {
          const nodes = els.filter((el) => isDark(el) === dark);
          if (!nodes.length) continue;
          nodes.forEach((el) => { el.removeAttribute("data-processed"); el.textContent = el.dataset.mermaidSource; el.dataset.mermaidTheme = dark ? "dark" : "default"; });
          mermaid.initialize({ startOnLoad: false, theme: dark ? "dark" : "default" });
          await mermaid.run({ nodes });
        }
      }).catch((e) => console.error(e));
    };
    const ro = new ResizeObserver((entries) => {
      const shown = entries.filter((e) => e.contentRect.width > 0).map((e) => e.target);
      shown.forEach((el) => ro.unobserve(el));
      if (shown.length) draw(shown);
    });
    diagrams.forEach((el) => ro.observe(el));
    let pending = 0;
    const recheck = () => {
      clearTimeout(pending);
      pending = setTimeout(() => {
        const flipped = diagrams.filter((el) => el.dataset.mermaidTheme && (isDark(el) ? "dark" : "default") !== el.dataset.mermaidTheme);
        if (flipped.length) draw(flipped);
      }, 150);
    };
    const mo = new MutationObserver(recheck);
    mo.observe(document.documentElement, { attributes: true });
    if (document.body) mo.observe(document.body, { attributes: true });
    </script>
    """
  end
end
