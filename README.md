# scry_time_series

The `time-series` kind for [Scry](https://github.com/joetjen/scry)
(lang_spec.md §8.2) — a `scry_<kind>` package (impl_spec.md §2), the
first real one built against
[`scry_core`](https://github.com/joetjen/scry_core)'s EP1/EP2
extension-point composition machinery
(`ScryCore.GrammarCompose.merge/2`), rather than the fixture-shaped
stand-ins `ScryCore.GrammarComposeTest` uses.

Scope, deliberately bounded: the `LAST <duration>` EP1(a) header
modifier only. `rate(<duration>)` (lang_spec's other time-series
keyword, an EP2 auto-imported call) needs a general auto-import
resolution mechanism (bare `name(args)` → core's own built-ins, then
each loaded kind's own auto-imported names) that doesn't exist
anywhere in this ecosystem yet — a separate, later increment, not
bundled in here. This package also doesn't execute anything: `LAST`
parses into `query.variant.select_ep1a`, same as any other EP1(b)/(c)/(d)
construct core itself never reads — there's no real adapter yet to run
it against. What this package proves is that grammar *and* Actions
composition both work end to end, for a real, separate library, not
just inside `scry_core`'s own test suite.

Source: <https://github.com/joetjen/scry_time_series>. Specs live in
the separate [`scry`](https://github.com/joetjen/scry) repository; the
composition machinery this composes against lives in
[`scry_core`](https://github.com/joetjen/scry_core).

## Usage

```elixir
{:ok, %ScryCore.Query{} = query} =
  ScryTimeSeries.parse(~s(SELECT metric LAST 5m { value }))

query.variant.select_ep1a
# {:last, 300}  -- 5 minutes, in exact seconds
```

A query with no `LAST` at all parses exactly the way `ScryCore.parse/1`
already handles it — `query.variant == %{}` — since the merged grammar
still runs every one of core's own rules unchanged; only `select_ep1a`
itself is new.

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
