defmodule KeenMarkdown.ContextTest do
  use ExUnit.Case, async: true

  alias KeenMarkdown.Context

  # Ids come from a per-document counter, not System.unique_integer/1, so a document
  # renders to the same bytes every time — content-hash dedup on upload relies on it.
  describe "deterministic ids" do
    test "next_id increments per prefix and threads the context" do
      ctx = Context.new(extensions: [])

      {"kd-demo-1", ctx} = Context.next_id(ctx, "kd-demo")
      {"kd-demo-2", ctx} = Context.next_id(ctx, "kd-demo")
      {"kd-app-1", _ctx} = Context.next_id(ctx, "kd-app")
    end

    test "a fresh context restarts every counter" do
      {"kd-demo-1", _} = Context.new(extensions: []) |> Context.next_id("kd-demo")
      {"kd-demo-1", _} = Context.new(extensions: []) |> Context.next_id("kd-demo")
    end

    test "next_demo_id remembers the last demo for a following run block" do
      ctx = Context.new(extensions: [])
      assert Context.last_demo(ctx) == nil

      {"kd-demo-1", ctx} = Context.next_demo_id(ctx)
      assert Context.last_demo(ctx) == "kd-demo-1"
    end
  end

  describe "private state" do
    test "is keyed by module and defaults when unset" do
      ctx = Context.new(extensions: [])

      assert Context.get_private(ctx, __MODULE__, :fallback) == :fallback

      ctx = Context.put_private(ctx, __MODULE__, [:a])
      assert Context.get_private(ctx, __MODULE__) == [:a]
    end
  end

  describe "extension resolution" do
    test "the default set is generic and installable" do
      assert KeenMarkdown.Extensions.Layout in Context.default_extensions()
      refute Enum.any?(Context.default_extensions(), &(&1 == KeenMarkdown.Extensions.Missing))
    end
  end
end
