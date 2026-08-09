defmodule Scry.TimeSeries.ExecutorTest do
  @moduledoc """
  `Scry.TimeSeries.Executor.run/5` -- `LAST`'s own two forms (lang_spec.
  md §8.2) actually filtering rows, not just parsing: the duration form
  against an explicit `now`, the range form, `LAST`'s own absence
  behaving identically to `Scry.Core.Executor.run/4`, and the recursive
  rewrite reaching a nested `SELECT` body item and a `WITH` binding's
  own value, not just the top-level query. The one real, documented
  data-typing requirement `Scry.TimeSeries.Executor`'s own moduledoc
  flags (a raw-string-stored timestamp field makes `LAST` silently
  filter *nothing*, not the reverse -- Erlang's own term order puts
  every string above every `DateTime` struct unconditionally) gets a
  test of its own too -- confirmed, not just claimed.
  """

  use ExUnit.Case, async: true

  alias Scry.Core.{Query, Rational}

  defmodule FakeEngine do
    @moduledoc """
    A minimal `Scry.Core.EngineBehaviour.execute/3` test double -- `conn`
    is a `%{source_path => rows}` map, delegating `WITH`/nested-`SELECT`
    orchestration and flat-query execution straight to `Scry.Core.
    QueryOps` (the same pattern `scry_core`'s own `Scry.Core.Test.
    ReferenceEngine` uses), so these tests exercise `Scry.TimeSeries.
    Executor`'s own `LAST`-lowering pass against a real, if generic,
    `execute/3` rather than the old `fetch/2` contract this package
    never actually depended on directly.
    """

    @behaviour Scry.Core.EngineBehaviour

    alias Scry.Core.{CombinedQuery, Query, QueryOps}

    @impl true
    def execute(data, %CombinedQuery{} = combined, params),
      do: QueryOps.run_document(data, combined, params, __MODULE__)

    def execute(data, %Query{} = query, params) do
      if Enum.any?(query.select, &match?(%Query{}, &1)) or
           (match?([_], query.source) and Map.has_key?(query.with_bindings, hd(query.source))) do
        QueryOps.run_document(data, query, params, __MODULE__)
      else
        case Map.fetch(data, query.source) do
          {:ok, rows} -> QueryOps.run_flat(rows, query, params)
          :error -> {:error, {:query_error, {:no_such_source, query.source}}}
        end
      end
    end
  end

  @now ~U[2026-01-01 12:00:00Z]

  @metrics [
    %{"host" => "a", "timestamp" => DateTime.add(@now, -60, :second), "value" => 1},
    %{"host" => "b", "timestamp" => DateTime.add(@now, -600, :second), "value" => 2},
    %{"host" => "c", "timestamp" => DateTime.add(@now, -3600, :second), "value" => 3}
  ]

  setup do
    %{conn: %{["metrics"] => @metrics}}
  end

  # `Scry.TimeSeries.Executor.run/5` (and `Scry.Core.Executor.run/4`,
  # which it delegates to) return a lazy `Scry.Core.Cursor.t()` now, not
  # `{:ok, [row()]}` -- drains it back to this suite's own
  # long-established shape.
  defp materialize({:ok, cursor}), do: {:ok, Scry.Core.Cursor.to_list(cursor)}
  defp materialize({:error, _} = err), do: err

  test "LAST <duration> OF <field> keeps only rows within the trailing window of `now`", %{
    conn: conn
  } do
    assert {:ok, query} =
             Scry.TimeSeries.parse("SELECT metrics LAST 5m OF timestamp { host, value }")

    assert {:ok, rows} =
             Scry.TimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    assert rows == [%{"host" => "a", "value" => 1}]
  end

  test "LAST <from> TO <to> OF <field> keeps only rows inside the absolute range", %{conn: conn} do
    assert {:ok, query} =
             Scry.TimeSeries.parse(
               "SELECT metrics LAST 2025-12-31T00:00:00Z TO 2026-01-01T11:55:00Z OF timestamp { host, value }"
             )

    assert {:ok, rows} = Scry.TimeSeries.Executor.run(query, FakeEngine, conn) |> materialize()

    assert Enum.sort(rows) ==
             Enum.sort([%{"host" => "b", "value" => 2}, %{"host" => "c", "value" => 3}])
  end

  test "no LAST at all behaves exactly as Scry.Core.Executor.run/4 already would", %{conn: conn} do
    assert {:ok, query} = Scry.TimeSeries.parse("SELECT metrics { host, value }")

    assert {:ok, via_ts_executor} =
             Scry.TimeSeries.Executor.run(query, FakeEngine, conn) |> materialize()

    assert {:ok, via_core_executor} =
             Scry.Core.Executor.run(query, FakeEngine, conn) |> materialize()

    assert via_ts_executor == via_core_executor
  end

  test "LAST combined with a real WHERE clause -- both filters apply", %{conn: conn} do
    assert {:ok, query} =
             Scry.TimeSeries.parse(
               "SELECT metrics LAST 5m OF timestamp WHERE value > 10 { host, value }"
             )

    assert {:ok, rows} =
             Scry.TimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    # Host "a" is inside the LAST window but fails value > 10.
    assert rows == []
  end

  test "LAST inside a WITH binding's own value is lowered too, not just the top-level query", %{
    conn: conn
  } do
    assert {:ok, query} =
             Scry.TimeSeries.parse(
               "WITH recent = SELECT metrics LAST 5m OF timestamp { host } SELECT recent { host }"
             )

    assert {:ok, rows} =
             Scry.TimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    assert rows == [%{"host" => "a"}]
  end

  test "LAST inside a nested SELECT body item is lowered too, not just the top-level query", %{
    conn: conn
  } do
    hosts = [%{"id" => "a"}]
    conn = Map.put(conn, ["hosts"], hosts)

    assert {:ok, query} =
             Scry.TimeSeries.parse(
               "SELECT hosts { id, SELECT metrics LAST 5m OF timestamp WHERE host = hosts.id { value } }"
             )

    assert {:ok, rows} =
             Scry.TimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    assert rows == [%{"id" => "a", "metrics" => [%{"value" => 1}]}]
  end

  test "a source whose own timestamp field is stored as a raw string (not a real DateTime/NaiveDateTime) silently keeps every row, filtering nothing -- a real, documented limitation, not this module's own bug" do
    # Genuinely outside any reasonable window (a year old) -- a correct
    # comparison would drop it; the miscompare this module's own
    # moduledoc documents keeps it instead.
    raw_string_rows = [
      %{
        "host" => "ancient",
        "timestamp" => DateTime.to_iso8601(DateTime.add(@now, -31_536_000, :second))
      }
    ]

    conn = %{["metrics"] => raw_string_rows}

    assert {:ok, query} = Scry.TimeSeries.parse("SELECT metrics LAST 5m OF timestamp { host }")

    assert {:ok, rows} =
             Scry.TimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    # `{:cmp, :ge, path, threshold}`'s own left-hand side is the row's
    # *own* field value, compared against the (real `DateTime.t()`)
    # threshold on the right -- `Scry.Core.Executor`'s own `term_order/2`
    # has no clause for a raw string against a `DateTime`, so it falls
    # through to Erlang's generic total term order, where every
    # bitstring (a string) sorts *above* every map (a `DateTime` struct)
    # unconditionally -- confirmed directly (`"..." >= ~U[...]` is
    # `true` in plain Kernel comparison too, not an artifact of this
    # module's own logic). `>=` against a raw-string field is therefore
    # always true, regardless of the instant either side actually
    # represents -- LAST silently filters *nothing* rather than
    # excluding what it should, the more dangerous direction (it still
    # looks like it's "working"), not the reverse this test's own name
    # might suggest at a glance.
    assert rows == [%{"host" => "ancient"}]
  end

  test "an unknown source surfaces the same error Scry.Core.Executor.run/4 already produces" do
    query = Query.new(["metrics"]) |> Query.select([{:field, ["host"]}])

    assert {:error, {:query_error, {:no_such_source, ["metrics"]}}} =
             Scry.TimeSeries.Executor.run(query, FakeEngine, %{}) |> materialize()
  end

  describe "rate(<duration>) (lang_spec.md §5.8/§8.2, scry_core's own built-in aggregate)" do
    # host "a": 4 rows spanning exactly 120s -- rate(30s) = 4*30/120 = 1.
    # host "b": 3 rows spanning exactly 60s -- rate(30s) = 3*30/60 = 1.5.
    # host "c": its one row sits well outside LAST 5m's own trailing
    # window -- proves LAST's filter runs *before* GROUP BY/rate ever
    # sees it, not that rate happens to also reject it.
    @rate_metrics [
      %{"host" => "a", "timestamp" => DateTime.add(@now, -240, :second)},
      %{"host" => "a", "timestamp" => DateTime.add(@now, -200, :second)},
      %{"host" => "a", "timestamp" => DateTime.add(@now, -160, :second)},
      %{"host" => "a", "timestamp" => DateTime.add(@now, -120, :second)},
      %{"host" => "b", "timestamp" => DateTime.add(@now, -90, :second)},
      %{"host" => "b", "timestamp" => DateTime.add(@now, -60, :second)},
      %{"host" => "b", "timestamp" => DateTime.add(@now, -30, :second)},
      %{"host" => "c", "timestamp" => DateTime.add(@now, -3600, :second)}
    ]

    test "the lang_spec.md §8.2 worked example, end to end: LAST establishes the window, rate reads its own independent duration" do
      conn = %{["metrics"] => @rate_metrics}

      assert {:ok, query} =
               Scry.TimeSeries.parse(
                 "SELECT metrics LAST 5m OF timestamp GROUP BY host { host, r: rate(30s) }"
               )

      assert {:ok, rows} =
               Scry.TimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

      # host "c" doesn't appear at all -- LAST already excluded its one
      # row before GROUP BY ever ran, so there's no group left for it.
      assert Enum.sort(rows) ==
               Enum.sort([
                 %{"host" => "a", "r" => 1},
                 %{"host" => "b", "r" => Rational.new(3, 2)}
               ])
    end

    test "rate(...) with no LAST clause anywhere in the query surfaces scry_core's own clear error" do
      conn = %{["metrics"] => @rate_metrics}

      assert {:ok, query} = Scry.TimeSeries.parse("SELECT metrics { r: rate(30s) }")

      assert_raise ArgumentError, ~r/needs a LAST <duration> OF <field> clause/, fn ->
        Scry.TimeSeries.Executor.run(query, FakeEngine, conn) |> materialize()
      end
    end
  end
end
