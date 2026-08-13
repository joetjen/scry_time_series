defmodule Scry.TimeSeries.GrammarParityTest do
  @moduledoc """
  A permanent regression guard for the equivalence this session's own
  scratch verification established (before switching `Scry.TimeSeries.
  parse/1` from the interpreted `Grammar.VM` path to the compiled
  `Scry.TimeSeries.Grammar.Compiled` path) between the two backends, for
  the *merged* core+time-series grammar specifically -- composition,
  not just a single grammar file, is the part `impl_spec.md` itself
  flags as most likely to surface a real divergence. See `scry_core`'s
  own identical test for the single-grammar case.
  """

  use ExUnit.Case, async: true

  alias Scry.TimeSeries.Grammar.Compiled

  setup_all do
    {:ok, analyzed} = Scry.TimeSeries.Grammar.compile()
    %{grammar: analyzed}
  end

  @queries [
    {"LAST <duration> OF <field> alone", "SELECT metrics LAST 5m OF timestamp { value }"},
    {"LAST <duration> OF <field> + WHERE",
     "SELECT metrics LAST 5m OF timestamp WHERE value > 10 { value }"},
    {"LAST <duration> OF <field> + GROUP BY + aggregate",
     "SELECT metrics LAST 1h OF timestamp GROUP BY region { region, total: sum(value) }"},
    {"LAST <from> TO <to> OF <field>, the range form",
     "SELECT metrics LAST 2026-01-01T00:00:00Z TO 2026-01-02T00:00:00Z OF timestamp { value }"},
    {"a plain query with no LAST at all", "SELECT metrics { value }"},
    {"block comment (via a commented-out WITH decl) before a LAST query",
     ";with x = SELECT y { z }\nSELECT metrics LAST 5m OF timestamp { value }"},
    {"LAST <duration> OF <field>, body items separated by a bare newline, no comma",
     "SELECT metrics LAST 5m OF timestamp {\n  region\n  value\n}"},
    {"LAST <from> TO <to> OF <field>, body items separated by a bare newline, no comma",
     "SELECT metrics LAST 2026-01-01T00:00:00Z TO 2026-01-02T00:00:00Z OF timestamp {\n  region\n  value\n}"}
  ]

  for {label, query} <- @queries do
    test "#{label}: Grammar.VM and Scry.TimeSeries.Grammar.Compiled agree", %{grammar: grammar} do
      vm_result = Grammar.VM.run(grammar, unquote(query), Scry.TimeSeries.Actions, nil)
      compiled_result = Compiled.run(unquote(query), nil)

      assert vm_result == compiled_result
    end
  end
end
