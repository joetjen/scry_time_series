defmodule ScryTimeSeriesTest do
  use ExUnit.Case, async: true

  alias ScryCore.{CombinedQuery, Query, Rational}

  test "LAST <duration>, the lang_spec.md §8.2 header modifier, minutes" do
    assert {:ok, %Query{} = q} = ScryTimeSeries.parse("SELECT metric LAST 5m { value }")
    assert q.variant == %{select_ep1a: {:last, 300}}
  end

  test "LAST <duration>, a sub-second duration resolves to an exact rational" do
    assert {:ok, %Query{} = q} = ScryTimeSeries.parse("SELECT metric LAST 500ms { value }")
    assert q.variant == %{select_ep1a: {:last, Rational.new(1, 2)}}
  end

  test "LAST is case-insensitive, matching every other structural keyword" do
    assert {:ok, %Query{} = q} = ScryTimeSeries.parse("SELECT metric last 1h { value }")
    assert q.variant == %{select_ep1a: {:last, 3600}}
  end

  test "a plain query with no LAST at all parses exactly as ScryCore.parse/1 already would" do
    assert {:ok, %Query{} = q} = ScryTimeSeries.parse("SELECT metric { value }")
    assert q.variant == %{}
    assert q.source == ["metric"]
    assert q.select == [{:field, ["value"]}]
  end

  test "LAST combined with a real WHERE clause -- the merged grammar still runs core's own logic" do
    assert {:ok, %Query{} = q} =
             ScryTimeSeries.parse("SELECT metric LAST 5m WHERE value > 10 { value }")

    assert q.variant == %{select_ep1a: {:last, 300}}
    assert q.wheres == [{:cmp, :gt, ["value"], 10}]
  end

  test "LAST combined with GROUP BY and a real aggregate" do
    assert {:ok, %Query{} = q} =
             ScryTimeSeries.parse(
               "SELECT metric LAST 1h GROUP BY region { region, total: avg(value) }"
             )

    assert q.variant == %{select_ep1a: {:last, 3600}}
    assert q.group_bys == [["region"]]

    assert q.select == [
             {:field, ["region"]},
             {:computed, "total", {:call, "avg", [{:field, ["value"]}]}}
           ]
  end

  test "a document-level construct (WITH) untouched by the EP1(a) extension point, through the delegated Actions module" do
    assert {:ok, %Query{} = q} =
             ScryTimeSeries.parse(
               "WITH recent = SELECT metric LAST 5m { value } SELECT recent { value }"
             )

    assert Map.has_key?(q.with_bindings, "recent")
    assert q.with_bindings["recent"].variant == %{select_ep1a: {:last, 300}}
  end

  test "a combinator (UNION) also composes correctly, returning a real %CombinedQuery{}" do
    assert {:ok, %CombinedQuery{} = q} =
             ScryTimeSeries.parse(
               "SELECT metric LAST 5m { value } UNION SELECT other_metric { value }"
             )

    assert q.op == :union
    assert q.left.variant == %{select_ep1a: {:last, 300}}
  end

  test "TYPE/FRAGMENT declarations, built entirely by core, still work through delegation" do
    assert {:ok, %Query{} = q} =
             ScryTimeSeries.parse(
               "TYPE Metric { value: Int } FRAGMENT v { value } SELECT metric LAST 5m { ...v }"
             )

    assert Map.has_key?(q.type_decls, "Metric")
    assert q.select == [{:field, ["value"]}]
    assert q.variant == %{select_ep1a: {:last, 300}}
  end

  test "a malformed LAST (missing duration) is a clear parse error" do
    assert {:error, _} = ScryTimeSeries.parse("SELECT metric LAST { value }")
  end

  test "LAST used after WHERE (not its own nominated position) is a parse error" do
    assert {:error, _} = ScryTimeSeries.parse("SELECT metric WHERE value > 1 LAST 5m { value }")
  end
end
