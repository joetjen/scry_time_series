defmodule Scry.TimeSeries.Actions do
  @moduledoc """
  Turns the *merged* (core + this package's own fragment) parse tree
  into a `%Scry.Core.Query{}`, the exact same target `Scry.Core.Actions`
  produces alone -- this module owns exactly the rules `priv/grammar.
  aether` adds (`select_ep1a`, lang_spec.md §8.2's `LAST <duration> OF
  <field>` / `LAST <from> TO <to> OF <field>`, plus its own
  `last_bound`/`last_duration`/`last_range` helper rules) and delegates
  every other rule/token straight through to `Scry.Core.Actions`'s own
  functions, which already know how to handle the rest of the merged
  grammar (everything core itself defines).

  **Delegation, not a generic composed-Actions mechanism.** `impl_spec.
  md` §4 describes composing Actions modules generally ("core's
  handlers as the base case, each loaded kind's contributed handlers
  merged in by rule name") as future design -- nothing implements that
  yet anywhere in this ecosystem. This module takes the smaller,
  concretely-verified path instead: `Scry.Core.Actions.handle_rule/3`/
  `handle_token/3` are ordinary public functions, callable directly.
  One real kind isn't enough evidence yet for what a second one would
  actually need generalized into a reusable `Scry.Core.ActionsCompose`
  -- promote this shape once a second real kind package needs the same
  thing, not speculatively now.

  **The subtlety that makes naive delegation wrong, confirmed
  empirically (scratch grammar against `Grammar.VM` directly) before
  writing this for real.** `ichor_runtime`'s own dispatcher
  (`Ichor.Actions.dispatch_rule/5`) calls `actions_module.handle_rule/3`,
  and on a `FunctionClauseError` whose `module`/`function`/`arity`
  match the *exact* `actions_module` passed to `Grammar.VM.run/4`,
  falls back to Ichor's own generic default (a single capture passed
  straight through, or a bare `%Ichor.Node{}` otherwise) --
  `Scry.Core.Actions` itself relies on exactly this for every bare
  alternation it defines no clause for (`predicate_lhs`, `field_name`,
  dozens more). A plain `handle_rule(rule, captures, ctx) ->
  Scry.Core.Actions.handle_rule(rule, captures, ctx)` catch-all breaks
  this: the `FunctionClauseError` it raises has `e.module ==
  Scry.Core.Actions`, which never matches `Scry.TimeSeries.Actions` (the
  module Ichor's own dispatcher is actually watching for), so Ichor
  re-raises instead of falling back -- confirmed by reproducing the
  exact crash (`field_name`, reached through a plain `SELECT metric
  LAST 5m { value }` query) before fixing it. The fix: catch
  `FunctionClauseError` here too, and once confirmed it's the *same*
  "no clause in `Scry.Core.Actions`" case, apply the identical fallback
  Ichor's own dispatcher would have -- `default_handle_rule/3` below is
  a direct port of `ichor_runtime`'s own private function of the same
  name (its own public building blocks, `Ichor.Actions.eval_all/2` and
  the `%Ichor.Node{}`/`%Ichor.Capture{}` structs, are used directly,
  not reimplemented).
  """

  @behaviour Ichor.Actions

  alias Ichor.Capture

  @impl true
  def handle_token(name, text, ctx) do
    Scry.Core.Actions.handle_token(name, text, ctx)
  rescue
    e in FunctionClauseError ->
      if delegate_had_no_clause?(e, :handle_token) do
        {:ok, text, ctx}
      else
        reraise e, __STACKTRACE__
      end
  end

  # lang_spec.md §8.2: "LAST <duration> OF <field>" / "LAST <from> TO
  # <to> OF <field>", EP1(a) header modifier, nominated position
  # "before where". `bound` is already `{:duration, seconds}` or
  # `{:range, from, to}` (this module's own `last_bound`/`last_duration`/
  # `last_range` clauses below); `field` resolves through core's own
  # `field_name` rule, entirely core's -- no new field-name parsing
  # written in this package at all. Neither `Scry.Core.Query` nor
  # `Scry.Core.Executor` knows what `{:last, ...}` means -- it's just
  # `query.variant.select_ep1a`, this package's own `Scry.TimeSeries.
  # Executor` (not `Scry.Core.Executor`) is what actually lowers it into
  # an ordinary `predicate()` before execution.
  @impl true
  def handle_rule(:select_ep1a, %{bound: bound_cap, field: field_cap}, ctx) do
    with {:ok, bound, ctx} <- bound_cap.eval.(ctx),
         {:ok, field, ctx} <- field_cap.eval.(ctx) do
      {:ok, {:last, bound, field}, ctx}
    end
  end

  def handle_rule(:last_bound, %{last_range: cap}, ctx), do: cap.eval.(ctx)
  def handle_rule(:last_bound, %{last_duration: cap}, ctx), do: cap.eval.(ctx)

  def handle_rule(:last_duration, %{duration: duration_cap}, ctx) do
    with {:ok, seconds, ctx} <- duration_cap.eval.(ctx) do
      {:ok, {:duration, seconds}, ctx}
    end
  end

  def handle_rule(:last_range, %{from: from_cap, to: to_cap}, ctx) do
    with {:ok, from, ctx} <- from_cap.eval.(ctx),
         {:ok, to, ctx} <- to_cap.eval.(ctx) do
      {:ok, {:range, from, to}, ctx}
    end
  end

  def handle_rule(rule, captures, ctx) do
    Scry.Core.Actions.handle_rule(rule, captures, ctx)
  rescue
    e in FunctionClauseError ->
      if delegate_had_no_clause?(e, :handle_rule) do
        default_handle_rule(rule, captures, ctx)
      else
        reraise e, __STACKTRACE__
      end
  end

  defp delegate_had_no_clause?(%FunctionClauseError{} = e, expected_function) do
    e.module == Scry.Core.Actions and e.function == expected_function and e.arity == 3
  end

  # `default_handle_rule/3`/`build_node/3`: a direct port of
  # `Ichor.Actions`'s own identically-named private functions
  # (`ichor_runtime`, `lib/ichor/actions.ex`) -- see this module's own
  # moduledoc for why a port, not a call, is necessary here.
  defp default_handle_rule(rule_name, captures, ctx) when map_size(captures) == 1 do
    case Map.to_list(captures) do
      [{_name, %Capture{} = cap}] -> cap.eval.(ctx)
      [{_name, list}] when is_list(list) -> build_node(rule_name, captures, ctx)
    end
  end

  defp default_handle_rule(rule_name, captures, ctx), do: build_node(rule_name, captures, ctx)

  defp build_node(rule_name, captures, ctx) do
    with {:ok, resolved, ctx} <- Ichor.Actions.eval_all(captures, ctx) do
      {:ok, %Ichor.Node{rule: rule_name, captures: resolved, span: nil}, ctx}
    end
  end
end
