defmodule KeenMarkdown.Extensions.Code do
  @moduledoc """
  A code block as an explicit directive — `:::code{lang=…}`.

  This is the directive form of a fenced code block: its body is captured **verbatim**
  (a raw-body directive), highlighted server-side, and wrapped in `kd-code`. Because the
  body is raw, it can show the authoring syntax itself — a `:::demo` example, a `:::` line,
  a nested fence — without the sample being parsed as real markup:

      :::code{lang=html}
      <web-multiselect name="langs">
        <option value="js">JavaScript</option>
      </web-multiselect>
      :::

  `lang` (or `language`) names the highlighter grammar; omit it for plain text. Ordinary
  ```` ```lang ```` fences still work and also render as code — `:::code` is the explicit,
  attribute-driven form for when the sample contains directive/fence syntax itself.
  """

  use KeenMarkdown.Extension

  alias KeenMarkdown.{Context, Renderer}

  @impl true
  def directives, do: ["code"]

  @impl true
  def raw_directives, do: ["code"]

  @impl true
  def render({:directive, "code", attrs, children}, ctx) do
    code = raw_text(children)
    lang = attrs["lang"] || attrs["language"]
    highlighted = Renderer.highlight(code, lang, ctx)
    {Context.component(ctx, :code, %{code: highlighted}, &default_code/2), ctx}
  end

  defp default_code(a, cls), do: [~s(<div class="#{cls.(:code)}">), a.code, "</div>"]

  # The raw body arrives as a single `{:raw, text}` child; trim only surrounding blank
  # lines so the code's own indentation is preserved.
  defp raw_text(children) do
    children
    |> Enum.map_join("\n", fn
      {:raw, text} -> text
      {:markdown, text} -> text
      _ -> ""
    end)
    |> String.trim("\n")
  end
end
