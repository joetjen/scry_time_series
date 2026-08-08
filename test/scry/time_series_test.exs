defmodule Scry.TimeSeriesTest do
  use ExUnit.Case, async: true

  alias Scry.Core.{CombinedQuery, Query, Rational}

  test "LAST <duration> OF <field>, the lang_spec.md §8.2 header modifier, minutes" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse("SELECT metric LAST 5m OF timestamp { value }")

    assert q.variant == %{select_ep1a: {:last, {:duration, 300}, "timestamp"}}
  end

  test "LAST <duration> OF <field>, a sub-second duration resolves to an exact rational" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse("SELECT metric LAST 500ms OF timestamp { value }")

    assert q.variant == %{select_ep1a: {:last, {:duration, Rational.new(1, 2)}, "timestamp"}}
  end

  test "LAST <from> TO <to> OF <field>, the range form" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse(
               "SELECT metric LAST 2026-01-01T00:00:00Z TO 2026-01-02T00:00:00Z OF timestamp { value }"
             )

    assert q.variant == %{
             select_ep1a:
               {:last, {:range, ~U[2026-01-01 00:00:00Z], ~U[2026-01-02 00:00:00Z]}, "timestamp"}
           }
  end

  test "OF accepts a backtick-escaped field name, same as any other keyword collision" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse("SELECT metric LAST 5m OF `select` { value }")

    assert q.variant == %{select_ep1a: {:last, {:duration, 300}, "select"}}
  end

  test "LAST/OF/TO are case-insensitive, matching every other structural keyword" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse("SELECT metric last 1h of timestamp { value }")

    assert q.variant == %{select_ep1a: {:last, {:duration, 3600}, "timestamp"}}

    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse(
               "SELECT metric LAST 2026-01-01T00:00:00Z to 2026-01-02T00:00:00Z of timestamp { value }"
             )

    assert q.variant == %{
             select_ep1a:
               {:last, {:range, ~U[2026-01-01 00:00:00Z], ~U[2026-01-02 00:00:00Z]}, "timestamp"}
           }
  end

  test "a plain query with no LAST at all parses exactly as Scry.Core.parse/1 already would" do
    assert {:ok, %Query{} = q} = Scry.TimeSeries.parse("SELECT metric { value }")
    assert q.variant == %{}
    assert q.source == ["metric"]
    assert q.select == [{:field, ["value"]}]
  end

  test "LAST combined with a real WHERE clause -- the merged grammar still runs core's own logic" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse(
               "SELECT metric LAST 5m OF timestamp WHERE value > 10 { value }"
             )

    assert q.variant == %{select_ep1a: {:last, {:duration, 300}, "timestamp"}}
    assert q.wheres == [{:cmp, :gt, ["value"], 10}]
  end

  test "LAST combined with GROUP BY and a real aggregate" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse(
               "SELECT metric LAST 1h OF timestamp GROUP BY region { region, total: avg(value) }"
             )

    assert q.variant == %{select_ep1a: {:last, {:duration, 3600}, "timestamp"}}
    assert q.group_bys == [["region"]]

    assert q.select == [
             {:field, ["region"]},
             {:computed, "total", {:call, "avg", [{:field, ["value"]}]}}
           ]
  end

  test "a document-level construct (WITH) untouched by the EP1(a) extension point, through the delegated Actions module" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse(
               "WITH recent = SELECT metric LAST 5m OF timestamp { value } SELECT recent { value }"
             )

    assert Map.has_key?(q.with_bindings, "recent")

    assert q.with_bindings["recent"].variant == %{
             select_ep1a: {:last, {:duration, 300}, "timestamp"}
           }
  end

  test "a combinator (UNION) also composes correctly, returning a real %CombinedQuery{}" do
    assert {:ok, %CombinedQuery{} = q} =
             Scry.TimeSeries.parse(
               "SELECT metric LAST 5m OF timestamp { value } UNION SELECT other_metric { value }"
             )

    assert q.op == :union
    assert q.left.variant == %{select_ep1a: {:last, {:duration, 300}, "timestamp"}}
  end

  test "TYPE/FRAGMENT declarations, built entirely by core, still work through delegation" do
    assert {:ok, %Query{} = q} =
             Scry.TimeSeries.parse(
               "TYPE Metric { value: Int } FRAGMENT v { value } SELECT metric LAST 5m OF timestamp { ...v }"
             )

    assert Map.has_key?(q.type_decls, "Metric")
    assert q.select == [{:field, ["value"]}]
    assert q.variant == %{select_ep1a: {:last, {:duration, 300}, "timestamp"}}
  end

  test "a malformed LAST (missing duration) is a clear parse error" do
    assert {:error, _} = Scry.TimeSeries.parse("SELECT metric LAST OF timestamp { value }")
  end

  test "a LAST missing its own OF <field> is a clear parse error -- neither form has an implicit timestamp field" do
    assert {:error, _} = Scry.TimeSeries.parse("SELECT metric LAST 5m { value }")

    assert {:error, _} =
             Scry.TimeSeries.parse(
               "SELECT metric LAST 2026-01-01T00:00:00Z TO 2026-01-02T00:00:00Z { value }"
             )
  end

  test "LAST used after WHERE (not its own nominated position) is a parse error" do
    assert {:error, _} =
             Scry.TimeSeries.parse("SELECT metric WHERE value > 1 LAST 5m OF timestamp { value }")
  end

  describe "Scry.Core.TypeCheck's category check (lang_spec.md §7), a real end-to-end case" do
    # scry_core's own grammar can never populate `:variant` on its own
    # (no kind fragment loaded there), so a real category-check failure
    # through actual query *text* -- not a hand-built %Query{} struct --
    # is only reachable through a kind package's own grammar, this one
    # included. `relational`/`olap` are the two kinds permanently
    # documented as structurally incapable of ever having EP1/EP2
    # vocabulary (lang_spec.md §2/§7) -- `LAST` is exactly that.
    test "a source declared TYPE ...: relational using LAST is a compile-time error" do
      assert {:error, {:kind_category_mismatch, "metric", "relational", [:select_ep1a]}} =
               Scry.TimeSeries.parse(
                 "TYPE metric: relational { value: Int } SELECT metric LAST 5m OF timestamp { value }"
               )
    end

    test "the same source declared TYPE ...: olap using LAST is also a compile-time error" do
      assert {:error, {:kind_category_mismatch, "metric", "olap", [:select_ep1a]}} =
               Scry.TimeSeries.parse(
                 "TYPE metric: olap { value: Int } SELECT metric LAST 5m OF timestamp { value }"
               )
    end

    test "an unmatched TYPE name (relational, but not this source) is inert, LAST still parses" do
      assert {:ok, %Query{} = q} =
               Scry.TimeSeries.parse(
                 "TYPE Other: relational { value: Int } SELECT metric LAST 5m OF timestamp { value }"
               )

      assert q.variant == %{select_ep1a: {:last, {:duration, 300}, "timestamp"}}
    end

    test "a TYPE with no kind tag at all never triggers the category check, LAST still parses" do
      assert {:ok, %Query{} = q} =
               Scry.TimeSeries.parse(
                 "TYPE metric { value: Int } SELECT metric LAST 5m OF timestamp { value }"
               )

      assert q.variant == %{select_ep1a: {:last, {:duration, 300}, "timestamp"}}
    end
  end
end
