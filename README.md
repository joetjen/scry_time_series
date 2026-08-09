# scry_time_series

The `time-series` kind for [Scry](https://github.com/joetjen/scry)
(lang_spec.md §8.2) — a `scry_<kind>` package (impl_spec.md §2), the
first real one built against
[`scry_core`](https://github.com/joetjen/scry_core)'s EP1/EP2
extension-point composition machinery
(`Scry.Core.GrammarCompose.merge/2`), rather than the fixture-shaped
stand-ins `Scry.Core.GrammarComposeTest` uses.

Scope, deliberately bounded: the `LAST <duration> OF <field>` / `LAST
<from> TO <to> OF <field>` EP1(a) header modifier is this package's own
contribution. `LAST` is fully executable —
`Scry.TimeSeries.Executor.run/5` lowers it into an ordinary predicate
before delegating to `Scry.Core.Executor.run/4`, which stays completely
unaware `LAST` exists at all. What this package proves is that grammar
*and* Actions composition both work end to end for a real, separate
library, and that a kind-specific executor can extend core's own
execution without a special case inside core itself.

`rate(<duration>)` (lang_spec's other time-series keyword) turned out
**not** to need the EP2 auto-import mechanism the design originally
assumed — it's an ordinary `scry_core`-owned built-in aggregate
(alongside `sum`/`avg`/`count`), unqualified and ungated by kind, the
same way every other aggregate already works. This package's only
involvement is that `lower_last/2` also populates
`%Scry.Core.Query{}.time_field` with `LAST`'s own `OF <field>` name —
the field `rate`'s own aggregate computation measures elapsed time
against — while staying otherwise completely unaware of what `rate`
does with it.

Source: <https://github.com/joetjen/scry_time_series>. Specs live in
the separate [`scry`](https://github.com/joetjen/scry) repository; the
composition machinery this composes against lives in
[`scry_core`](https://github.com/joetjen/scry_core).

## Usage

```elixir
{:ok, %Scry.Core.Query{} = query} =
  Scry.TimeSeries.parse(~s(SELECT metric LAST 5m OF timestamp { value }))

query.variant.select_ep1a
# {:last, {:duration, 300}, "timestamp"}  -- 5 minutes, in exact seconds

{:ok, cursor} = Scry.TimeSeries.Executor.run(query, MyEngine, conn)
rows = Scry.Core.Cursor.to_list(cursor)
```

`Scry.TimeSeries.Executor.run/5` returns a lazy `Scry.Core.Cursor.t()`
now, not a materialized list — the same widened contract
`Scry.Core.Executor.run/4` (which it delegates to) already has, see
`scry_core`'s own `Scry.Core.Cursor` moduledoc for the full pull-based
API.

A query with no `LAST` at all parses (and executes) exactly the way
`Scry.Core.parse/1`/`Scry.Core.Executor.run/4` already handle it —
`query.variant == %{}` — since the merged grammar still runs every one
of core's own rules unchanged; only `select_ep1a` itself is new.

**Important:** `LAST`'s own threshold is a real `DateTime.t()` — a
source whose own timestamp field is stored as a raw, unparsed string
rather than a real `DateTime`/`NaiveDateTime` will silently filter
*nothing* (not the reverse), since `Scry.Core.Executor`'s own comparison
logic has no clause for that pairing and falls back to Erlang's generic
term order, where a string always sorts above a `DateTime` struct
regardless of the instant either represents. `Scry.TimeSeries.Executor`'s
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
