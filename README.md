# scry_time_series

The `time-series` kind for [Scry](https://github.com/joetjen/scry)
(lang_spec.md §8.2) — a `scry_<kind>` package (impl_spec.md §2), the
first real one built against
[`scry_core`](https://github.com/joetjen/scry_core)'s EP1/EP2
extension-point composition machinery
(`ScryCore.GrammarCompose.merge/2`), rather than the fixture-shaped
stand-ins `ScryCore.GrammarComposeTest` uses.

Scope, deliberately bounded: the `LAST <duration> OF <field>` / `LAST
<from> TO <to> OF <field>` EP1(a) header modifier only. `rate(<duration>)`
(lang_spec's other time-series keyword, an EP2 auto-imported call) needs
a general auto-import resolution mechanism (bare `name(args)` → core's
own built-ins, then each loaded kind's own auto-imported names) that
doesn't exist anywhere in this ecosystem yet — a separate, later
increment, not bundled in here. `LAST` itself is fully executable —
`ScryTimeSeries.Executor.run/5` lowers it into an ordinary predicate
before delegating to `ScryCore.Executor.run/4`, which stays completely
unaware `LAST` exists at all. What this package proves is that grammar
*and* Actions composition both work end to end for a real, separate
library, and that a kind-specific executor can extend core's own
execution without a special case inside core itself.

Source: <https://github.com/joetjen/scry_time_series>. Specs live in
the separate [`scry`](https://github.com/joetjen/scry) repository; the
composition machinery this composes against lives in
[`scry_core`](https://github.com/joetjen/scry_core).

## Usage

```elixir
{:ok, %ScryCore.Query{} = query} =
  ScryTimeSeries.parse(~s(SELECT metric LAST 5m OF timestamp { value }))

query.variant.select_ep1a
# {:last, {:duration, 300}, "timestamp"}  -- 5 minutes, in exact seconds

{:ok, cursor} = ScryTimeSeries.Executor.run(query, MyEngine, conn)
rows = ScryCore.Cursor.to_list(cursor)
```

`ScryTimeSeries.Executor.run/5` returns a lazy `ScryCore.Cursor.t()`
now, not a materialized list — the same widened contract
`ScryCore.Executor.run/4` (which it delegates to) already has, see
`scry_core`'s own `ScryCore.Cursor` moduledoc for the full pull-based
API.

A query with no `LAST` at all parses (and executes) exactly the way
`ScryCore.parse/1`/`ScryCore.Executor.run/4` already handle it —
`query.variant == %{}` — since the merged grammar still runs every one
of core's own rules unchanged; only `select_ep1a` itself is new.

**Important:** `LAST`'s own threshold is a real `DateTime.t()` — a
source whose own timestamp field is stored as a raw, unparsed string
rather than a real `DateTime`/`NaiveDateTime` will silently filter
*nothing* (not the reverse), since `ScryCore.Executor`'s own comparison
logic has no clause for that pairing and falls back to Erlang's generic
term order, where a string always sorts above a `DateTime` struct
regardless of the instant either represents. `ScryTimeSeries.Executor`'s
own moduledoc has the full mechanics.

## Installation

```elixir
def deps do
  [
    {:scry_time_series, "~> 0.1.0"}
  ]
end
```

## Documentation

Documentation is generated with [ExDoc](https://github.com/elixir-lang/ex_doc):

- Released versions are published to [HexDocs](https://hexdocs.pm) once the
  package ships, at <https://hexdocs.pm/scry_time_series>.
- Latest `main` is built and deployed automatically by
  [`.github/workflows/docs.yml`](.github/workflows/docs.yml) to
  [GitHub Pages](https://joetjen.github.io/scry_time_series/) on every push to `main`.
