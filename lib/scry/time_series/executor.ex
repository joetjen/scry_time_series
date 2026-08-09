defmodule Scry.TimeSeries.Executor do
  @moduledoc """
  `LAST <duration> OF <field>` / `LAST <from> TO <to> OF <field>`'s own
  execution (lang_spec.md §8.2) -- `run/5` here, not `Scry.Core.Executor
  .run/4` directly, is this package's own intended entry point once a
  query might use `LAST` at all. `Scry.Core.Executor` stays completely
  unaware `LAST` exists: this module *lowers* it into an ordinary
  `predicate()` (`{:cmp, :ge, [field], threshold}`, or an `{:and, ...}`
  of two such comparisons for the range form) folded into `wheres`
  *before* handing the whole, now-`LAST`-free query tree to core --
  the exact "kind-specific executor calls into core for the parts of a
  query that are still just core, handling only its own EP1/EP2
  contributions itself" split impl_spec.md §2 describes, not a special
  case core needs to know about.

  **Why lowering, not a parallel row-filtering step of its own:**
  `query.wheres` already composes with everything else in the pipeline
  (correlation, `GROUP BY`, nested `SELECT`) for free, entirely through
  machinery `Scry.Core.Executor` already has -- a `LAST`-derived
  predicate is not a different *kind* of filter from an ordinary
  `WHERE`, just one this package generates instead of a person typing
  it. Duplicating any part of `Scry.Core.Executor`'s own filtering,
  correlation, or nested-execution logic here to apply `LAST`
  separately would be real, unnecessary work solving an already-solved
  problem.

  **Walks the *whole* query tree, not just the top level.** `LAST` can
  appear on a nested `SELECT` body item or inside a `WITH` binding's
  own value, exactly as validly as at the top -- `rewrite/2` recurses
  into `select` (a nested `%Scry.Core.Query{}` body item) and
  `with_bindings` (each value already `Query.t()`, `Scry.Core.
  CombinedQuery`'s own moduledoc: a combinator never appears in either
  position) before `Scry.Core.Executor.run/4` ever sees the tree, so a
  `LAST` three levels deep gets lowered exactly the same way a
  top-level one does -- one pre-pass, not a special case duplicated at
  every nesting depth.

  **`now`, not a hidden `DateTime.utc_now()` call.** `run/5`'s own
  `now` parameter (defaulting to `DateTime.utc_now()`) is what the
  duration form's own trailing window is computed relative to --
  threading it explicitly, rather than calling `DateTime.utc_now()`
  deep inside a private function, is what makes "5 minutes before a
  known instant" a deterministic, ordinary value in tests instead of a
  moving target.

  **The one real, found-not-invented data-typing requirement this
  surfaces, worth stating plainly:** a `LAST` predicate's own
  threshold is a real `DateTime.t()` (`DATE`'s own token shape, lang_
  spec.md §4), and `Scry.Core.Executor`'s own comparison logic
  (`term_order/2`) has real, correct handling for `DateTime`-vs-
  `DateTime`/`NaiveDateTime`-vs-`NaiveDateTime` -- but *not* for a raw
  `String.t()` compared against a `DateTime`. A source whose own
  timestamp field is stored as an unparsed ISO 8601 *string* rather
  than a real `DateTime`/`NaiveDateTime` silently filters *nothing* --
  not the reverse, confirmed empirically (not assumed) against a real
  test, since it's the easier direction to get backwards by intuition
  alone: `eval_predicate/4`'s own `{:cmp, op, lhs, rhs}` compares the
  row's *own* field value (`lhs`, here a raw string) against the
  threshold (`rhs`, a real `DateTime`), and Erlang's own total term
  order puts every bitstring (a string) *above* every map (what a
  `DateTime` struct actually is) unconditionally -- so `field_value >=
  threshold` is always `true` regardless of which instant either side
  actually represents, keeping every row instead of the ones actually
  inside the window. The more dangerous direction of the two possible
  bugs here, precisely because it still looks like `LAST` is "working"
  (rows still come back, just unfiltered) rather than obviously broken.
  This isn't a new problem `LAST` introduces -- an ordinary `WHERE
  timestamp >= "2026-01-01T00:00:00Z"` already has the identical
  requirement today, since core's own `DATE` token already parses that
  literal to a real `DateTime`/`NaiveDateTime`/`Date` -- but `LAST` is
  the first construct in this package to *generate* such a comparison
  rather than a person writing it, so it's worth stating explicitly
  here: a time-series source needs its own
  timestamp field to already be a real, parsed value by the time
  `Scry.Core.EngineBehaviour.execute/3` returns it, the same way any
  other properly-typed backend column would be.

  **`lower_last/2` also populates `query.time_field`**, a genuine
  top-level `%Scry.Core.Query{}` field (unlike `variant`, which this
  same function empties) that survives past this lowering pass --
  `Scry.Core.QueryOps`'s own `rate(<duration>)` aggregate (lang_spec.md
  §5.8) reads it to know which field to measure elapsed time against.
  This package stays otherwise unaware of what `rate` does or how it
  uses that value -- `lower_last/2` only ever supplies the field name
  (the same `[field]` path already built for the `LAST` predicate
  itself, not a second, independently-derived one), the same "kind-
  specific executor lowers its own contribution, core stays otherwise
  unaware" split this module's own moduledoc already describes for
  `LAST` itself.
  """

  alias Scry.Core.{CombinedQuery, Executor, Query, Rational}

  @doc """
  Like `Scry.Core.Executor.run/4`, but lowers every `LAST` occurrence
  anywhere in `query_or_combined`'s own tree into an ordinary
  `predicate()` first (this module's own moduledoc has the full
  mechanics), then delegates entirely to `Scry.Core.Executor.run/4` --
  the returned `Scry.Core.Cursor.t()`, and every error shape, are
  exactly what that function would produce for the already-lowered
  query (including a lazily-raised `Scry.Core.Executor.QueryError` once
  a caller pulls far enough to reach it -- this module never touches
  the cursor itself, so that laziness is unaffected by the `LAST`
  lowering pass above it). `now` is the instant the duration form's
  own trailing window is computed against; irrelevant (never read) for
  a query using only the range form, or no `LAST` at all.
  """
  @spec run(Query.t() | CombinedQuery.t(), module(), term(), map(), DateTime.t()) ::
          {:ok, Scry.Core.Cursor.t()} | {:error, term()}
  def run(query_or_combined, engine_module, conn, params \\ %{}, now \\ DateTime.utc_now()) do
    query_or_combined
    |> rewrite(now)
    |> Executor.run(engine_module, conn, params)
  end

  defp rewrite(%Query{} = query, now) do
    query
    |> lower_last(now)
    |> rewrite_select(now)
    |> rewrite_with_bindings(now)
  end

  defp rewrite(%CombinedQuery{left: left, right: right} = combined, now),
    do: %{combined | left: rewrite(left, now), right: rewrite(right, now)}

  defp lower_last(%Query{variant: %{select_ep1a: {:last, bound, field}} = variant} = query, now) do
    path = [field]
    predicate = last_predicate(bound, path, now)

    %{
      query
      | wheres: [predicate | query.wheres],
        variant: Map.delete(variant, :select_ep1a),
        time_field: path
    }
  end

  defp lower_last(%Query{} = query, _now), do: query

  defp rewrite_select(%Query{select: items} = query, now),
    do: %{query | select: Enum.map(items, &rewrite_body_item(&1, now))}

  defp rewrite_body_item(%Query{} = nested, now), do: rewrite(nested, now)
  defp rewrite_body_item(other, _now), do: other

  defp rewrite_with_bindings(%Query{with_bindings: bindings} = query, now),
    do: %{
      query
      | with_bindings: Map.new(bindings, fn {name, bound} -> {name, rewrite(bound, now)} end)
    }

  defp last_predicate({:duration, seconds}, path, now) do
    threshold = DateTime.add(now, -round_microseconds(seconds), :microsecond)
    {:cmp, :ge, path, threshold}
  end

  defp last_predicate({:range, from, to}, path, _now) do
    {:and, {:cmp, :ge, path, from}, {:cmp, :le, path, to}}
  end

  # `seconds` is an exact `Scry.Core.Rational.t() | integer()` (`DURATION`'s
  # own token shape) -- scaled to microseconds and rounded, since
  # `DateTime.add/3` needs a plain integer and Elixir's own `DateTime`
  # has no finer precision than that anyway (a duration finer than a
  # microsecond, e.g. `1ns`, genuinely can't be represented exactly at
  # this boundary -- rounding, not truncating, keeps the error at most
  # half a microsecond either way rather than always biased one
  # direction).
  defp round_microseconds(seconds),
    do: seconds |> Rational.mul(1_000_000) |> Rational.to_float() |> round()
end
