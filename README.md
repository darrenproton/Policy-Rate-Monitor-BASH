# BIS Policy Rate Monitor (Bash)

A single-file Bash tool that discovers, downloads and tidies the BIS *Central bank policy rates*
dataset, then produces a latest-snapshot report — table, chart, `summary.csv`/`summary.json` and a
self-documenting `report.md` — for a chosen set of countries. It also draws the chart **in your
terminal** so you can see the result without opening a file.

No Python, no gnuplot — just `bash`, the standard Unix toolchain, and ImageMagick for the PNG.

![BIS policy rates step chart](out/policy_rates.png)

*Example output: US, euro area (XM), UK, Japan and Switzerland policy rates, 2015→present. The lines
**step** because policy rates are forward-filled (a rate holds until the bank changes it). You can
see Switzerland's negative-rate era, the 2022–23 hiking cycle, and Japan's recent exit from zero.*

## Two views from one run — the report PNG *and* the live terminal

Every `report` writes the PNG into `report.md` **and** draws the same series as an ASCII chart in
your terminal, so you can sanity-check the result without leaving the shell:

![The same run shown as the report PNG above and an ASCII chart in the terminal below](out/terminal-and-report.png)

*A `GB` run over the full history (1959→present): the rendered step chart in the report (top) and the
zero-dependency ASCII chart printed to the terminal (bottom) — the UK's near-17 % peak in 1979 is
unmistakable in both.*

## How it meets the brief

| Brief deliverable | Where |
|---|---|
| Source code | `policy-rate-monitor.sh` — one monolith, three subcommands (`fetch`, `transform`, `report`) |
| `out/summary.csv`, `out/summary.json` | snapshot per country, **enriched** with attributes (unit, unit multiplier, decimals, series title, source, last-change date) |
| `out/policy_rates.png` | step chart (correct for forward-filled rates), drawn with ImageMagick — and an ASCII version printed to the terminal |
| `out/report.md` | snapshot table, chart, per-series definitions & notes, provenance footer |
| ≥ 3 unit tests (parsing, change calc, dedupe) | `tests/run-tests.sh` — 11 assertions across 4 groups |
| CLI (Option A) | `./policy-rate-monitor.sh fetch / transform / report` |
| AI-usage note | bottom of this file |

## Requirements

`bash` (3.2+, so macOS's system bash is fine), `curl`, `unzip`, `awk`, and **ImageMagick**
(`convert`) for the PNG. All standard or one `brew install imagemagick` / `apt install imagemagick`
away. Optional: `chafa` or `img2sixel` to render the PNG *inline* in a capable terminal.

## Usage

Three steps: **fetch → transform → report**.

```bash
./policy-rate-monitor.sh fetch                                   # download + cache the bulk CSV (with provenance)
./policy-rate-monitor.sh transform                               # quote-aware parse into a tidy TSV
./policy-rate-monitor.sh report --countries "US,XM,GB,JP,CH" --start 2015-01-01
```

The `report` step writes the four deliverables to `out/` **and** prints an ASCII chart to your
terminal.

### `report` options

| Option | Description |
|--------|-------------|
| `--countries` | Comma-separated REF_AREA codes. **Euro area is `XM`** (not EA/EU); `EA`/`EU` are auto-mapped to `XM`. |
| `--start` / `--end` | Window bounds, `YYYY-MM-DD`. `--end` also takes the snapshot *as of* that date. |
| `--out` / `--label` | Output folder / filename prefix (to keep variants side by side). |

Environment overrides: `BULK_URL`, `DATA_DIR` (default `./data`), `OUT_DIR` (default `./out`).

## Outputs

Written to `out/` (these are the brief's deliverables):

- **`summary.csv` / `summary.json`** — one row per country: latest rate, last-change date, the move,
  and the enrichment attributes (unit, multiplier, decimals, series title, source).
- **`policy_rates.png`** — a step chart with a light grid, year axis and a legend.
- **`report.md`** — snapshot table, the chart, each series' official definition & source, and a
  provenance footer (source URL, download time, size, SHA-256).

## Notes on the data (why the code is shaped the way it is)

- The BIS flat CSV uses **selective RFC-4180 quoting** — some fields are quoted *because they
  contain commas* (e.g. Thailand's `"Intervention rate, repo rate."`). A naive `awk -F,` silently
  shifts every column after it, so the parser is **quote-aware** (`csvsplit`), with a fast no-quote
  path for the rows that don't need it.
- Each coded cell is `CODE: Label` (e.g. `US: United States`); the parser splits code from label.
- Rates are **forward-filled** (a value repeats daily until it changes), so the report dedupes each
  series to its **change-points** before computing the latest move and drawing the step chart.
- Daily (`D`) and monthly (`M`) series coexist; the tool prefers daily and parses both
  `YYYY-MM-DD` and `YYYY-MM` dates via a portable `days_from_civil` routine (no `gawk`-only
  `mktime`).
- Missing observations (`OBS_VALUE=NaN`) are dropped.

## Tests

```bash
./tests/run-tests.sh
```

Covers the three pieces the brief calls out — **parsing** (quote-aware split + NaN drop),
**dedupe** (forward-filled runs → change-points), **change calculation** (the last-move delta) —
plus the date-math round-trip the chart depends on.

## Data source

BIS Data Portal — *Central bank policy rates*, bulk flat CSV:
<https://data.bis.org/static/bulk/WS_CBPOL_csv_flat.zip> (topic: <https://data.bis.org/topics/CBPOL>).
The download is cached under `data/` (gitignored).

## AI usage note

Full disclosure: **this Bash tool is a port of my Python implementation** of the same exercise (a
separate repo). The architecture — the `fetch → transform → report` pipeline, the module
boundaries, the data-handling decisions (quote-aware parsing, change-point dedupe, attribute
enrichment) — was designed and proven there, with the design worked out collaboratively as a plan.
This repo is the result of asking **Claude (Opus) to port that design into a single portable Bash
file** in one pass: the whole implementation here — the `awk` routines, the `days_from_civil` date
math (chosen to avoid `gawk`-only `mktime`), the ImageMagick MVG chart drawing, and the ASCII
terminal preview — was AI-generated from that prompt, then reviewed and verified by me.

What I verified manually: I ran the full pipeline end-to-end against the live BIS dataset, ran the
test suite, and eyeballed both the PNG and the terminal chart against known history (Switzerland's
negative-rate era, the 2022–23 hiking cycle, Japan's exit from zero). Two concrete bugs caught
during the port: (1) the **RFC-4180 quoted-comma trap** — the BIS flat CSV quotes some fields
*because* they contain commas (e.g. Thailand's `"Intervention rate, repo rate."`), so a naive
`awk -F,` silently shifts every later column; caught with a field-count check and a spot-check on
Thailand's row, fixed with a character-walking quote-aware splitter. (2) The chart functions
initially re-parsed the change-point files as date *strings* when those files already held integer
day-numbers, collapsing every point onto the left edge — found by eyeballing the ASCII preview (the
x-axis read `1970 … -2737850787130131`) and fixed by consuming the day-numbers directly. The
terminal ASCII chart earns its keep as a built-in sanity check: if the picture looks wrong, the
numbers are wrong.
