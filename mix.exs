defmodule KeenMarkdown.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/KeenMate/keen-markdown"

  def project do
    [
      app: :keen_markdown,
      version: @version,
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      description: description(),
      package: package(),
      source_url: @source_url,
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:mdex, "~> 0.2"},
      {:lumis, "~> 0.1"},
      {:yaml_elixir, "~> 2.9"}
    ]
  end

  defp description do
    "An extensible markdown-superset rendering engine: YAML front matter, nestable " <>
      ":::directives, role-flagged code fences, and server-side highlighting, rendered " <>
      "into page regions (head/body/footer) rather than a single HTML string."
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib mix.exs README.md)
    ]
  end
end
