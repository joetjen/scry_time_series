defmodule Scry.TimeSeries do
  @moduledoc """
  The `time-series` kind for [Scry](https://github.com/joetjen/scry)
  (lang_spec.md §8.2) -- `LAST <duration> OF <field>` / `LAST <from> TO
  <to> OF <field>` only, this package's own README/CHANGELOG have the
  full scope reasoning.

  `parse/1` mirrors `Scry.Core.parse/1`'s own shape and is the intended
  entry point for anything outside this package that only needs to
  parse -- it closes the gap `Scry.Core.parse/1`'s own moduledoc names
  directly: "no kind's grammar fragment is merged in (`Scry.Core.
  GrammarCompose` exists, but nothing calls it here yet)." This was the
  first real thing that did. `Scry.TimeSeries.Executor.run/5` is the
  intended entry point for anything that also needs to *execute* a
  parsed query -- `LAST` means nothing to `Scry.Core.Executor` on its
  own, that module's own moduledoc has the full "why a separate
  executor, not a special case in core" reasoning.
  """

  alias Scry.Core.{CombinedQuery, Query}

  @doc """
  Parses `source` (Scry query text) into a `%Scry.Core.Query{}` (or a
  `%Scry.Core.CombinedQuery{}`, per `Scry.Core.parse/1`'s own combinator
  handling), using `Scry.TimeSeries.Grammar.Compiled` -- checked-in,
  pre-generated from core merged with this package's own fragment (see
  `Scry.TimeSeries.Grammar`'s own moduledoc). A query using `LAST
  <duration> OF <field>` resolves it into `query.variant.select_ep1a`
  (`{:last, {:duration, seconds}, field}`, `seconds` an exact rational
  number); `LAST <from> TO <to> OF <field>` resolves to `{:last,
  {:range, from, to}, field}` instead. A query with no `LAST` at all
  behaves exactly as `Scry.Core.parse/1` already does, since every one
  of core's own rules is unchanged by this package's own composition.
  Neither form is executed by `parse/1` itself -- see `Scry.TimeSeries.
  Executor.run/5` for that.
  """
  @spec parse(String.t()) :: {:ok, Query.t() | CombinedQuery.t()} | {:error, term()}
  def parse(source) when is_binary(source) do
    Scry.TimeSeries.Grammar.Compiled.run(source, nil)
  end
end
