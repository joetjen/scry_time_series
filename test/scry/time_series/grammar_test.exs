defmodule Scry.TimeSeries.GrammarTest do
  use ExUnit.Case, async: true

  test "compile/0 merges this package's own fragment with core's grammar and analyzes cleanly" do
    assert {:ok, %Aether.Grammar{} = grammar} = Scry.TimeSeries.Grammar.compile()
    assert grammar.root == :document
    assert Map.has_key?(grammar.rules, :select_ep1a)
  end
end
