import Config

# Use the Lumis engine for MDEx server-side syntax highlighting. A host application
# that embeds keen_markdown must carry this same line — it configures the `:mdex_native`
# application, and highlighting is opt-in (the precompiled NIF bundles no engine).
config :mdex_native, syntax_highlighter: :lumis
