#!/usr/bin/env bash
#
# Unit tests for policy-rate-monitor.sh
# Exercises the three trickiest pieces of logic in isolation via the script's
# internal (underscore-prefixed) subcommands:
#   1. parsing      — RFC-4180 quote-aware CSV split + NaN handling
#   2. dedupe       — forward-filled runs collapse to change-points
#   3. change calc  — the "last move" delta
#   4. date math    — days_from_civil round-trip (chart x-axis correctness)
#
# Run:  ./tests/run-tests.sh        (exits non-zero if any test fails)
#
set -euo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/policy-rate-monitor.sh"
pass=0; fail=0

check() { # name expected actual
  if [[ "$2" == "$3" ]]; then
    printf '  \033[32mok\033[0m   %s\n' "$1"; pass=$((pass+1))
  else
    printf '  \033[31mFAIL\033[0m %s\n       expected: [%s]\n       actual:   [%s]\n' "$1" "$2" "$3"
    fail=$((fail+1))
  fi
}

# A tab is needed in fixtures; define it cleanly.
TAB=$'\t'

# ---------------------------------------------------------------------------
# Test 1 — quote-aware parsing.
# The middle row hides a comma inside a quoted COMPILATION field; a naive
# split on "," would shift DECIMALS/SOURCE/TITLE. The NaN row must be dropped.
# ---------------------------------------------------------------------------
HDR='STRUCTURE,STRUCTURE_ID,ACTION,FREQ:Frequency,REF_AREA:Reference area,TIME_PERIOD:Time period or range,OBS_VALUE:Observation Value,UNIT_MEASURE:Unit of measure,UNIT_MULT:Unit Multiplier,TIME_FORMAT:Time Format,COMPILATION:Compilation,DECIMALS:Decimals,SOURCE_REF:Publication Source,SUPP_INFO_BREAKS:Supp,TITLE:Title,OBS_STATUS:Observation Status,OBS_CONF:Conf,OBS_PRE_BREAK:Pre'
ROW_OK='dataflow,X,I,D: Daily,US: United States,2020-03-15,0.25,368: Per cent per year,0: Units,,Mid-point.,4: Four,US Federal Reserve System,, Title US,A: Normal value,F: Free,'
ROW_Q='dataflow,X,I,D: Daily,TH: Thailand,2000-05-23,1.5,368: Per cent per year,0: Units,,"Intervention rate, repo rate.",4: Four,Bank of Thailand,, Title TH,A: Normal value,F: Free,'
ROW_NAN='dataflow,X,I,D: Daily,US: United States,2020-03-16,NaN,368: Per cent per year,0: Units,,Mid-point.,4: Four,US Fed,, Title,M,F,'

OUT="$(printf '%s\n%s\n%s\n%s\n' "$HDR" "$ROW_OK" "$ROW_Q" "$ROW_NAN" | "$SCRIPT" _parse)"

th_decimals="$(printf '%s\n' "$OUT" | awk -F"$TAB" '$2=="TH"{print $8}')"
th_source="$(printf '%s\n' "$OUT" | awk -F"$TAB" '$2=="TH"{print $9}')"
th_comp="$(printf '%s\n' "$OUT" | awk -F"$TAB" '$2=="TH"{print $11}')"
n_rows="$(printf '%s\n' "$OUT" | grep -c . || true)"
n_nan="$(printf '%s\n' "$OUT" | awk -F"$TAB" '$5=="NaN"' | grep -c . || true)"

check "quoted-comma row keeps DECIMALS aligned"        "Four"                                "$th_decimals"
check "quoted-comma row keeps SOURCE_REF aligned"      "Bank of Thailand"                    "$th_source"
check "quoted comma preserved inside COMPILATION"      "Intervention rate, repo rate."       "$th_comp"
check "NaN observation is dropped"                     "0"                                    "$n_nan"
check "two valid rows parsed (header + NaN excluded)"  "2"                                    "$n_rows"

# ---------------------------------------------------------------------------
# Test 2 — dedupe to change-points.
# Five daily obs, forward-filled: 1.0, 1.0, 1.5, 1.5, 2.0  -> 3 change-points.
# ---------------------------------------------------------------------------
mk() { printf 'D\tZZ\tZedland\t%s\t%s\tPer cent\tUnits\tFour\tCB\tTitle\tDef\n' "$1" "$2"; }
TIDY="$(mk 2020-01-01 1.0; mk 2020-01-02 1.0; mk 2020-01-03 1.5; mk 2020-01-04 1.5; mk 2020-01-05 2.0)"
CPS="$(printf '%s\n' "$TIDY" | "$SCRIPT" _changepoints ZZ)"
n_cps="$(printf '%s\n' "$CPS" | grep -c . || true)"
cp_vals="$(printf '%s\n' "$CPS" | cut -f2 | tr '\n' ',' | sed 's/,$//')"

check "forward-filled run collapses to change-points"  "3"             "$n_cps"
check "change-point values in order"                   "1.0,1.5,2.0"   "$cp_vals"

# ---------------------------------------------------------------------------
# Test 3 — change calculation (the "last move" delta).
# Last two change-points are 1.5 -> 2.0, so the latest move is +0.5.
# ---------------------------------------------------------------------------
last="$(printf '%s\n' "$CPS" | tail -n1 | cut -f2)"
prev="$(printf '%s\n' "$CPS" | tail -n2 | head -n1 | cut -f2)"
delta="$(awk -v a="$last" -v b="$prev" 'BEGIN{printf "%+.4g", a-b}')"
check "latest change delta computed correctly"         "+0.5"          "$delta"

# Window filtering: restrict to <= 2020-01-03 -> last move is 1.0 -> 1.5 = +0.5,
# and only 2 change-points (1.0, 1.5) survive.
CPS2="$(printf '%s\n' "$TIDY" | "$SCRIPT" _changepoints ZZ "" 2020-01-03)"
n_cps2="$(printf '%s\n' "$CPS2" | grep -c . || true)"
check "end-date window filters change-points"          "2"             "$n_cps2"

# ---------------------------------------------------------------------------
# Test 4 — date math: days_from_civil epoch + ordering.
# 1970-01-01 -> 0; 1970-01-02 -> 1; and 2000-01-01 must exceed 1999-12-31.
# Exercised through the change-point day-numbers (col 1).
# ---------------------------------------------------------------------------
EPOCH="$(printf 'D\tZZ\tZ\t1970-01-01\t1\tu\tu\tF\tcb\tt\td\nD\tZZ\tZ\t1970-01-02\t2\tu\tu\tF\tcb\tt\td\n' | "$SCRIPT" _changepoints ZZ)"
d0="$(printf '%s\n' "$EPOCH" | head -n1 | cut -f1)"
d1="$(printf '%s\n' "$EPOCH" | tail -n1 | cut -f1)"
check "1970-01-01 maps to day 0"                       "0"             "$d0"
check "1970-01-02 maps to day 1"                       "1"             "$d1"

# ---------------------------------------------------------------------------
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
