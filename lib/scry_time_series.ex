defmodule ScryTimeSeries do
  @moduledoc """
  The `time-series` kind for [Scry](https://github.com/joetjen/scry)
  (lang_spec.md §8.2) -- `LAST <duration>` only, this package's own
  README/CHANGELOG have the full scope reasoning.

  `parse/1` mirrors `ScryCore.parse/1`'s own shape and is the intended
  entry point for anything outside this package, the exact same way --
  it closes the gap `ScryCore.parse/1`'s own moduledoc names directly:
  "no kind's grammar fragment is merged in (`ScryCore.GrammarCompose`
  exists, but nothing calls it here yet)." This is the first real thing
  that does.
  """

  alias ScryCore.{CombinedQuery, Query}

  @doc """
  Parses `source` (Scry query text) into a `%ScryCore.Query{}` (or a
  `%ScryCore.CombinedQuery{}`, per `ScryCore.parse/1`'s own combinator
  handling), using the grammar `ScryTimeSeries.Grammar.compile/0`
  produces (core merged with this package's own fragment) and
  `ScryTimeSeries.Actions`. A query using `LAST <duration>` resolves it
  into `query.variant.select_ep1a` (`{:last, seconds}`, an exact
  rational number of seconds); a query with no `LAST` at all behaves
  exactly as `ScryCore.parse/1` already does, since every one of
  core's own rules is unchanged by this package's own composition.
  """
  @spec parse(String.t()) :: {:ok, Query.t() | CombinedQuery.t()} | {:error, term()}
  def parse(source) when is_binary(source) do
    with {:ok, grammar} <- ScryTimeSeries.Grammar.compile() do
      Grammar.VM.run(grammar, source, ScryTimeSeries.Actions, nil)
    end
  end
end
