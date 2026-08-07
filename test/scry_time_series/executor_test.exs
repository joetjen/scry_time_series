defmodule ScryTimeSeries.ExecutorTest do
  @moduledoc """
  `ScryTimeSeries.Executor.run/5` -- `LAST`'s own two forms (lang_spec.
  md §8.2) actually filtering rows, not just parsing: the duration form
  against an explicit `now`, the range form, `LAST`'s own absence
  behaving identically to `ScryCore.Executor.run/4`, and the recursive
  rewrite reaching a nested `SELECT` body item and a `WITH` binding's
  own value, not just the top-level query. The one real, documented
  data-typing requirement `ScryTimeSeries.Executor`'s own moduledoc
  flags (a raw-string-stored timestamp field makes `LAST` silently
  filter *nothing*, not the reverse -- Erlang's own term order puts
  every string above every `DateTime` struct unconditionally) gets a
  test of its own too -- confirmed, not just claimed.
  """

  use ExUnit.Case, async: true

  alias ScryCore.Query

  defmodule FakeEngine do
    @moduledoc false
    @behaviour ScryCore.EngineBehaviour

    @impl true
    def fetch(data, source) do
      case Map.fetch(data, source) do
        {:ok, rows} -> {:ok, rows}
        :error -> {:error, {:no_such_source, source}}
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

  # `ScryTimeSeries.Executor.run/5` (and `ScryCore.Executor.run/4`,
  # which it delegates to) return a lazy `ScryCore.Cursor.t()` now, not
  # `{:ok, [row()]}` -- drains it back to this suite's own
  # long-established shape.
  defp materialize({:ok, cursor}), do: {:ok, ScryCore.Cursor.to_list(cursor)}
  defp materialize({:error, _} = err), do: err

  test "LAST <duration> OF <field> keeps only rows within the trailing window of `now`", %{
    conn: conn
  } do
    assert {:ok, query} =
             ScryTimeSeries.parse("SELECT metrics LAST 5m OF timestamp { host, value }")

    assert {:ok, rows} =
             ScryTimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    assert rows == [%{"host" => "a", "value" => 1}]
  end

  test "LAST <from> TO <to> OF <field> keeps only rows inside the absolute range", %{conn: conn} do
    assert {:ok, query} =
             ScryTimeSeries.parse(
               "SELECT metrics LAST 2025-12-31T00:00:00Z TO 2026-01-01T11:55:00Z OF timestamp { host, value }"
             )

    assert {:ok, rows} = ScryTimeSeries.Executor.run(query, FakeEngine, conn) |> materialize()

    assert Enum.sort(rows) ==
             Enum.sort([%{"host" => "b", "value" => 2}, %{"host" => "c", "value" => 3}])
  end

  test "no LAST at all behaves exactly as ScryCore.Executor.run/4 already would", %{conn: conn} do
    assert {:ok, query} = ScryTimeSeries.parse("SELECT metrics { host, value }")

    assert {:ok, via_ts_executor} =
             ScryTimeSeries.Executor.run(query, FakeEngine, conn) |> materialize()

    assert {:ok, via_core_executor} =
             ScryCore.Executor.run(query, FakeEngine, conn) |> materialize()

    assert via_ts_executor == via_core_executor
  end

  test "LAST combined with a real WHERE clause -- both filters apply", %{conn: conn} do
    assert {:ok, query} =
             ScryTimeSeries.parse(
               "SELECT metrics LAST 5m OF timestamp WHERE value > 10 { host, value }"
             )

    assert {:ok, rows} =
             ScryTimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    # Host "a" is inside the LAST window but fails value > 10.
    assert rows == []
  end

  test "LAST inside a WITH binding's own value is lowered too, not just the top-level query", %{
    conn: conn
  } do
    assert {:ok, query} =
             ScryTimeSeries.parse(
               "WITH recent = SELECT metrics LAST 5m OF timestamp { host } SELECT recent { host }"
             )

    assert {:ok, rows} =
             ScryTimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    assert rows == [%{"host" => "a"}]
  end

  test "LAST inside a nested SELECT body item is lowered too, not just the top-level query", %{
    conn: conn
  } do
    hosts = [%{"id" => "a"}]
    conn = Map.put(conn, ["hosts"], hosts)

    assert {:ok, query} =
             ScryTimeSeries.parse(
               "SELECT hosts { id, SELECT metrics LAST 5m OF timestamp WHERE host = hosts.id { value } }"
             )

    assert {:ok, rows} =
             ScryTimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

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

    assert {:ok, query} = ScryTimeSeries.parse("SELECT metrics LAST 5m OF timestamp { host }")

    assert {:ok, rows} =
             ScryTimeSeries.Executor.run(query, FakeEngine, conn, %{}, @now) |> materialize()

    # `{:cmp, :ge, path, threshold}`'s own left-hand side is the row's
    # *own* field value, compared against the (real `DateTime.t()`)
    # threshold on the right -- `ScryCore.Executor`'s own `term_order/2`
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

  test "an unknown source surfaces the same error ScryCore.Executor.run/4 already produces" do
    query = Query.new(["metrics"]) |> Query.select([{:field, ["host"]}])

    assert {:error, {:no_such_source, ["metrics"]}} =
             ScryTimeSeries.Executor.run(query, FakeEngine, %{}) |> materialize()
  end
end
