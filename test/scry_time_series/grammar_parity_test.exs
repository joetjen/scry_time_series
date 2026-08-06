defmodule ScryTimeSeries.GrammarParityTest do
  @moduledoc """
  A permanent regression guard for the equivalence this session's own
  scratch verification established (before switching `ScryTimeSeries.
  parse/1` from the interpreted `Grammar.VM` path to the compiled
  `ScryTimeSeries.Grammar.Compiled` path) between the two backends, for
  the *merged* core+time-series grammar specifically -- composition,
  not just a single grammar file, is the part `impl_spec.md` itself
  flags as most likely to surface a real divergence. See `scry_core`'s
  own identical test for the single-grammar case.
  """

  use ExUnit.Case, async: true

  alias ScryTimeSeries.Grammar.Compiled

  setup_all do
    {:ok, analyzed} = ScryTimeSeries.Grammar.compile()
    %{grammar: analyzed}
  end

  @queries [
    {"LAST alone", "SELECT metrics LAST 5m { value }"},
    {"LAST + WHERE", "SELECT metrics LAST 5m WHERE value > 10 { value }"},
    {"LAST + GROUP BY + aggregate",
     "SELECT metrics LAST 1h GROUP BY region { region, total: sum(value) }"},
    {"a plain query with no LAST at all", "SELECT metrics { value }"},
    {"block comment (via a commented-out WITH decl) before a LAST query",
     ";with x = SELECT y { z }\nSELECT metrics LAST 5m { value }"}
  ]

  for {label, query} <- @queries do
    test "#{label}: Grammar.VM and ScryTimeSeries.Grammar.Compiled agree", %{grammar: grammar} do
      vm_result = Grammar.VM.run(grammar, unquote(query), ScryTimeSeries.Actions, nil)
      compiled_result = Compiled.run(unquote(query), nil)

      assert vm_result == compiled_result
    end
  end
end
