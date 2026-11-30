defmodule KeenMarkdown.DirectiveParser do
  @moduledoc """
  Parses the keen_markdown superset into a nested block tree.

  Grammar (line-oriented, code-fence-aware):

    * `:::name{attrs}` opens a container directive; a lone `:::` closes it.
      Directives nest (e.g. `columns` > `col` > `card`).
    * ```` ```lang flags ```` opens a fenced code block; content up to the closing
      fence is captured verbatim (so `:::` *inside* code is NOT treated as a directive).
    * Everything else accumulates into `{:markdown, text}` runs.

  ## Raw-body directives

  `parse/2` takes a set of directive names whose body is captured **verbatim** — for a
  code/demo block whose content is source, not nested markdown. A raw directive holds a
  single `{:raw, text}` child; its body runs to the matching close, tracking `:::` depth
  so a *balanced* directive example (a whole `:::demo … :::`) can be shown inside a
  `:::code` block without ending it early.

  Node shapes returned by `parse/1,2`:

    * `{:directive, name, attrs_map, children}`
    * `{:markdown, text}`
    * `{:fence, lang, flags_list, code}`
    * `{:raw, text}` — only ever the sole child of a raw-body directive
  """

  @type node_t ::
          {:directive, String.t(), map(), [node_t]}
          | {:markdown, String.t()}
          | {:fence, String.t(), [String.t()], String.t()}
          | {:raw, String.t()}

  @open_re ~r/^:::+\s*([a-zA-Z][\w-]*)\s*(\{.*\})?\s*$/
  @close_re ~r/^:::+\s*$/
  @fence_re ~r/^\s*(`{3,}|~{3,})\s*(\S*)\s*(.*?)\s*$/

  @spec parse(String.t(), Enumerable.t()) :: [node_t]
  def parse(body, raw_directives \\ []) when is_binary(body) do
    raw = MapSet.new(raw_directives)
    lines = String.split(body, ~r/\r?\n/)
    {nodes, _rest} = do_parse(lines, [], [], raw)
    nodes
  end

  # do_parse(lines, acc_nodes_reversed, md_buf_reversed, raw_names) -> {nodes, remaining}
  # Returns when it consumes a closing `:::` line (nested) or runs out of lines (top level).
  defp do_parse([], acc, md, _raw), do: {finish(acc, md), []}

  defp do_parse([line | rest], acc, md, raw) do
    cond do
      Regex.match?(@close_re, line) ->
        {finish(acc, md), rest}

      match = Regex.run(@fence_re, line) ->
        handle_fence(match, rest, acc, md, raw)

      match = Regex.run(@open_re, line) ->
        handle_directive(match, rest, acc, md, raw)

      true ->
        do_parse(rest, acc, [line | md], raw)
    end
  end

  defp handle_fence([_, marker, lang, info], rest, acc, md, raw) do
    {code_lines, after_fence} = take_until_fence(rest, marker, [])
    flags = info |> String.split(~r/\s+/, trim: true)
    fence = {:fence, lang, flags, Enum.join(code_lines, "\n")}
    acc = [fence | flush_md(md, acc)]
    do_parse(after_fence, acc, [], raw)
  end

  # `Regex.run/2` drops trailing groups that did not participate, so an attribute-less
  # `:::columns` matches as 2 elements while `:::columns{…}` matches as 3. Normalise the
  # short form rather than complicating @open_re — `parse_attrs/1` already handles nil.
  defp handle_directive([full, name], rest, acc, md, raw),
    do: handle_directive([full, name, nil], rest, acc, md, raw)

  defp handle_directive([_, name, attrs_str], rest, acc, md, raw) do
    {children, after_children} =
      if MapSet.member?(raw, name) do
        {lines, remaining} = take_raw_body(rest, 0, [])
        {[{:raw, Enum.join(lines, "\n")}], remaining}
      else
        do_parse(rest, [], [], raw)
      end

    directive = {:directive, name, parse_attrs(attrs_str), children}
    acc = [directive | flush_md(md, acc)]
    do_parse(after_children, acc, [], raw)
  end

  # Verbatim capture for a raw-body directive: take lines to the matching close, counting
  # `:::` open/close depth so a balanced nested directive example survives as text. An
  # unbalanced open in the body (an illustrative fragment) is the accepted limitation.
  defp take_raw_body([], _depth, acc), do: {Enum.reverse(acc), []}

  defp take_raw_body([line | rest], depth, acc) do
    cond do
      Regex.match?(@close_re, line) and depth == 0 -> {Enum.reverse(acc), rest}
      Regex.match?(@close_re, line) -> take_raw_body(rest, depth - 1, [line | acc])
      Regex.match?(@open_re, line) -> take_raw_body(rest, depth + 1, [line | acc])
      true -> take_raw_body(rest, depth, [line | acc])
    end
  end

  defp take_until_fence([], _marker, code), do: {Enum.reverse(code), []}

  defp take_until_fence([line | rest], marker, code) do
    if closing_fence?(line, marker) do
      {Enum.reverse(code), rest}
    else
      take_until_fence(rest, marker, [line | code])
    end
  end

  # A closing fence uses the same character and is *at least as long* as the opener, so a
  # ```-fenced sample can be shown verbatim inside a ````-fenced block without ending it.
  defp closing_fence?(line, marker) do
    char = String.first(marker)
    Regex.match?(~r/^\s*#{Regex.escape(char)}{#{String.length(marker)},}\s*$/, line)
  end

  # ---- markdown buffer helpers ----

  defp finish(acc, md), do: Enum.reverse(flush_md(md, acc))

  defp flush_md([], acc), do: acc

  defp flush_md(md, acc) do
    text = md |> Enum.reverse() |> Enum.join("\n")

    if String.trim(text) == "" do
      acc
    else
      [{:markdown, text} | acc]
    end
  end

  # ---- {key=val key2="v2" bare} attribute parser ----
  # Keys may contain `-` and `.` (`data-set=…`, `complaint.channel=phone` — a namespaced key).

  @doc false
  def parse_attrs(nil), do: %{}

  def parse_attrs(str) do
    inner =
      str
      |> String.trim()
      |> String.trim_leading("{")
      |> String.trim_trailing("}")

    # 5 capture groups -> each scan match is [full, key, dquoted, squoted, bare, flag]
    ~r/([\w.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|(\S+))|([\w.-]+)/
    |> Regex.scan(inner)
    |> Enum.reduce(%{}, fn match, m ->
      case pad(match) do
        [_, k, dq, sq, bare, ""] when k != "" -> Map.put(m, k, first_present([dq, sq, bare]))
        [_, "", "", "", "", flag] when flag != "" -> Map.put(m, flag, true)
        _ -> m
      end
    end)
  end

  # Regex.scan omits trailing unmatched groups; pad to a fixed 6-element shape.
  defp pad(match) do
    match ++ List.duplicate("", 6 - length(match))
  end

  defp first_present(vals), do: Enum.find(vals, "", &(&1 != ""))
end
