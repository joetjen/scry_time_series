defmodule ScryTimeSeries.Grammar do
  @moduledoc """
  Compiles this package's own `priv/grammar.aether` fragment, merges it
  with core's own grammar (`ScryCore.Grammar.compile_unanalyzed/0` +
  `ScryCore.GrammarCompose.merge/2`), and analyzes the result --
  `impl_spec.md` §4's own composition mechanics, exercised for the
  first time by a real, separate package rather than `ScryCore.
  GrammarComposeTest`'s own fixtures.

  Recompiles from source every call, the same "no `mix ichor.gen`
  -equivalent build step exists yet" posture `ScryCore.Grammar`'s own
  moduledoc documents -- revisit both together once that exists.

  Uses `:code.priv_dir/1`, not a path relative to the current working
  directory -- the same reasoning `ScryCore.Grammar`'s own moduledoc
  gives: this needs to resolve correctly both from this package's own
  test suite and from a downstream adapter depending on this package
  as an ordinary compiled dependency.
  """

  # See ScryCore.Grammar's own identical attribute/comment for why this
  # is registered rather than a bare module attribute, and why the
  # Sobelow skip below is justified the same way theirs is.
  Module.register_attribute(__MODULE__, :sobelow_skip, persist: true)

  @doc """
  Parses this package's own fragment, merges it with core's own
  unanalyzed grammar, and runs `Grammar.Analysis` on the merged result.
  """
  @sobelow_skip ["Traversal.FileModule"]
  @spec compile() :: {:ok, Aether.Grammar.t()} | {:error, term()}
  def compile do
    path = grammar_path()

    with {:ok, source} <- File.read(path),
         {:ok, fragment} <- Aether.Parser.parse(source, path),
         {:ok, core} <- ScryCore.Grammar.compile_unanalyzed(),
         {:ok, merged} <- ScryCore.GrammarCompose.merge(core, fragment) do
      Grammar.Analysis.run(merged)
    end
  end

  @doc false
  @spec grammar_path() :: String.t()
  def grammar_path, do: Path.join(:code.priv_dir(:scry_time_series), "grammar.aether")
end
