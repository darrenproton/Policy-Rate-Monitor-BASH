#!/usr/bin/env bash
#
# Policy Rate Monitor — Bash implementation
# Fetches a BIS bulk CSV dataset, extracts it, and reports on it.
#
set -euo pipefail
IFS=$'\n\t'

# --- Config -----------------------------------------------------------------
# BIS bulk flat-CSV download. Swap this for the policy-rates dataset (CBPOL)
# once confirmed: https://data.bis.org/topics/CBPOL
# Default below is the LBS file used while testing download speed.
DATA_URL="${DATA_URL:-https://data.bis.org/static/bulk/WS_LBS_D_PUB_csv_flat.zip}"
WORK_DIR="${WORK_DIR:-./data}"
ZIP_PATH="$WORK_DIR/$(basename "$DATA_URL")"

# --- Helpers ----------------------------------------------------------------
log() { printf '>> %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Policy Rate Monitor (Bash)

Usage:
  ./policy-rate-monitor.sh [--force] [--help]

Options:
  --force   Re-download even if the zip already exists.
  --help    Show this help.

Env overrides:
  DATA_URL  Bulk CSV zip to fetch.
  WORK_DIR  Where to download/extract (default: ./data).
EOF
}

# --- Steps ------------------------------------------------------------------
fetch() {
  mkdir -p "$WORK_DIR"
  if [[ -f "$ZIP_PATH" && "${FORCE:-0}" != "1" ]]; then
    log "Zip already present: $ZIP_PATH (use --force to re-download)"
    return
  fi
  log "Downloading $DATA_URL"
  curl -L --fail --progress-bar -o "$ZIP_PATH" "$DATA_URL" \
    || die "download failed"
}

extract() {
  log "Extracting $ZIP_PATH"
  unzip -o -d "$WORK_DIR" "$ZIP_PATH" >/dev/null || die "extract failed"
}

report() {
  local csv
  csv="$(find "$WORK_DIR" -maxdepth 1 -name '*.csv' | head -n1)"
  [[ -n "$csv" ]] || die "no CSV found in $WORK_DIR"
  log "Reporting on $csv"

  echo "Rows:    $(($(wc -l < "$csv") - 1))"
  echo "Columns: $(head -n1 "$csv" | awk -F',' '{print NF}')"
  echo
  echo "Header:"
  head -n1 "$csv" | tr ',' '\n' | nl

  # TODO: implement the actual policy-rate monitoring, e.g. with awk:
  #   - select the latest period per reference area
  #   - print country, latest policy rate, and change vs previous period
  #   - flag anything that moved
  echo
  echo "TODO: parse latest policy rate per country and report changes."
}

# --- Main -------------------------------------------------------------------
main() {
  FORCE=0
  for arg in "$@"; do
    case "$arg" in
      --force) FORCE=1 ;;
      --help|-h) usage; exit 0 ;;
      *) die "unknown option: $arg (try --help)" ;;
    esac
  done
  fetch
  extract
  report
}

main "$@"
