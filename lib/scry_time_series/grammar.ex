defmodule ScryTimeSeries.Grammar do
  @moduledoc """
  Compiles this package's own `priv/grammar.aether` fragment, merges it
  with core's own grammar (`ScryCore.Grammar.compile_unanalyzed/0` +
  `ScryCore.GrammarCompose.merge/2`), and analyzes the result --
  `impl_spec.md` §4's own composition mechanics, exercised for the
  first time by a real, separate package rather than `ScryCore.
  GrammarComposeTest`'s own fixtures.

  **Not** the production parse path anymore -- `ScryTimeSeries.parse/1`
  calls the checked-in, pre-generated `ScryTimeSeries.Grammar.Compiled`
  (`priv/gen/generate_compiled_grammar.exs` is its generator, run by
  hand; never hand-edit the generated file). `compile/0` here stays,
  for the same two reasons `scry_core`'s own `ScryCore.Grammar.compile/
  0` does: the generator script itself needs the merged-but-uncompiled
  grammar, and it's a cheap, direct way to test the merge/composition
  mechanics themselves without round-tripping through codegen. See
  `ScryCore.Grammar`'s own moduledoc (in `scry_core`) for why the
  production path is a manually-run script rather than an automatic
  Mix compiler -- identical reasoning applies here.

  Uses `:code.priv_dir/1`, not a path relative to the current working
  directory -- the same reasoning `ScryCore.Grammar`'s own moduledoc
  gives: this needs to resolve correctly both from this package's own
  test suite and from a downstream adapter depending on this package
  as an ordinary compiled dependency.
  """

  # See ScryCore.Grammar's own identical `@compile {:no_warn_undefined,
  # ...}` comment for the full reasoning -- `Aether.Parser.parse/2`/
  # `Grammar.Analysis.run/1` are genuinely undefined when this module
  # compiles as a dependency of a package that never declares `ichor`
  # itself (e.g. `scry_test_engine_time_series`), and neither is ever
  # actually called by such a consumer.
  @compile {:no_warn_undefined, {Aether.Parser, :parse, 2}}
  @compile {:no_warn_undefined, {Grammar.Analysis, :run, 1}}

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
