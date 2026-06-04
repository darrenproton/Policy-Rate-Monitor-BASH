#!/usr/bin/env bash
#
# Policy Rate Monitor — BIS central bank policy rates, in one Bash file.
# ---------------------------------------------------------------------------
# A self-contained monolith that:
#   1. fetch     discovers + downloads the BIS "Central bank policy rates
#                (CSV, flat)" bulk ZIP and caches it (with provenance).
#   2. transform parses the quote-aware flat CSV into a tidy TSV.
#   3. report    computes a latest snapshot for a set of countries and writes
#                out/summary.csv, out/summary.json, out/policy_rates.png and
#                out/report.md — and draws the chart in your terminal too.
#
# Targets bash 3.2+ (macOS) and bash 4+/5 (Debian). Pure POSIX tooling plus
# ImageMagick for the PNG. No gnuplot, no Python.
#
# Usage:
#   ./policy-rate-monitor.sh fetch [--force]
#   ./policy-rate-monitor.sh transform
#   ./policy-rate-monitor.sh report --countries "US,XM,GB,JP,CH" --start 2015-01-01
#   ./policy-rate-monitor.sh report --help
#
set -euo pipefail

# --- Config -----------------------------------------------------------------
BULK_URL="${BULK_URL:-https://data.bis.org/static/bulk/WS_CBPOL_csv_flat.zip}"
DATAFLOW_PAGE="${DATAFLOW_PAGE:-https://data.bis.org/topics/CBPOL}"
DATA_DIR="${DATA_DIR:-./data}"
OUT_DIR="${OUT_DIR:-./out}"
ZIP_PATH="$DATA_DIR/WS_CBPOL_csv_flat.zip"
CSV_PATH="$DATA_DIR/WS_CBPOL_csv_flat.csv"
TIDY_PATH="$DATA_DIR/tidy.tsv"
META_PATH="$DATA_DIR/provenance.json"

# Euro area is XM in the BIS reference-area codelist, never EA/EU.
EURO_AREA_NOTE="Euro area is 'XM' (not EA/EU) in the BIS codelist."

# --- Helpers ----------------------------------------------------------------
log()  { printf '\033[2m>>\033[0m %s\n' "$*" >&2; }
ok()   { printf '\033[32m\xe2\x9c\x93\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1"; }

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}'
  else echo "unavailable"; fi
}

filesize() { wc -c < "$1" | tr -d ' '; }
now_utc()  { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

# Temp-dir cleanup, fired once on script exit (a RETURN trap would re-fire for
# every later function return, where the local $tmp is out of scope under -u).
_CLEANUP=()
cleanup() { local d; for d in ${_CLEANUP[@]+"${_CLEANUP[@]}"}; do [[ -n "$d" ]] && rm -rf "$d"; done; }
trap cleanup EXIT

# ===========================================================================
# AWK LIBRARY — shared functions, prepended to every awk program we run.
# ===========================================================================
# csvsplit():  RFC-4180 quote-aware field split (the BIS flat CSV hides commas
#              inside quoted fields, so a naive FS="," corrupts later columns).
# codepart()/labelpart(): split a "CODE: Label" cell.
# days_from_civil(): integer days since 1970-01-01 (Howard Hinnant's algorithm)
#              — portable date math without gawk's mktime.
AWKLIB='
function csvsplit(line, arr,   n,i,c,nx,field,inq,len) {
  n=0; field=""; inq=0; len=length(line)
  for (i=1;i<=len;i++) {
    c=substr(line,i,1)
    if (inq) {
      if (c=="\"") { nx=substr(line,i+1,1); if (nx=="\"") { field=field "\""; i++ } else inq=0 }
      else field=field c
    } else {
      if (c=="\"") inq=1
      else if (c==",") { arr[++n]=field; field="" }
      else field=field c
    }
  }
  arr[++n]=field
  return n
}
function ltrim(s){ sub(/^[ \t]+/,"",s); return s }
function rtrim(s){ sub(/[ \t]+$/,"",s); return s }
function trim(s){ return rtrim(ltrim(s)) }
function codepart(s,   p){ p=index(s,":"); return (p? substr(s,1,p-1) : s) }
function labelpart(s,   p){ p=index(s,": "); if(!p){p=index(s,":"); return(p?trim(substr(s,p+1)):s)} return trim(substr(s,p+1)) }
function days_from_civil(y,m,d,   era,yoe,doy,doe){
  y -= (m<=2)
  era = int((y>=0?y:y-399)/400)
  yoe = y - era*400
  doy = int((153*(m + (m>2?-3:9)) + 2)/5) + d-1
  doe = yoe*365 + int(yoe/4) - int(yoe/100) + doy
  return era*146097 + doe - 719468
}
function datedays(s,   a,n){
  gsub(/[^0-9-]/,"",s)
  n=split(s,a,"-")
  if (n<2) return ""
  if (n==2) a[3]=15
  return days_from_civil(a[1]+0,a[2]+0,a[3]+0)
}
'

# run_awk 'PROGRAM' [-v k=v ...] [files...]
# awk requires -v assignments *before* the program text, so peel them off first.
run_awk() {
  local prog="$1"; shift
  local opts=()
  while [[ "${1:-}" == "-v" ]]; do opts+=("$1" "$2"); shift 2; done
  awk ${opts[@]+"${opts[@]}"} "$AWKLIB
$prog" "$@"
}

# ===========================================================================
# fetch — discover, download, verify and cache the bulk CSV.
# ===========================================================================
cmd_fetch() {
  local force=0
  for a in "$@"; do case "$a" in --force) force=1;; *) die "fetch: unknown arg $a";; esac; done
  need curl; need unzip
  mkdir -p "$DATA_DIR"

  if [[ -f "$CSV_PATH" && $force -eq 0 ]]; then
    ok "CSV already cached: $CSV_PATH (use --force to re-download)"
    return
  fi
  log "Discovering bulk download from $DATAFLOW_PAGE"
  log "Downloading $BULK_URL"
  curl -L --fail --progress-bar -o "$ZIP_PATH" "$BULK_URL" || die "download failed"
  log "Extracting CSV"
  local inner
  inner="$(unzip -Z1 "$ZIP_PATH" | grep -i '\.csv$' | head -n1)" || die "no CSV in zip"
  unzip -p "$ZIP_PATH" "$inner" > "$CSV_PATH" || die "extract failed"

  cat > "$META_PATH" <<EOF
{
  "source_url": "$BULK_URL",
  "topic_page": "$DATAFLOW_PAGE",
  "downloaded_utc": "$(now_utc)",
  "zip_bytes": $(filesize "$ZIP_PATH"),
  "csv_bytes": $(filesize "$CSV_PATH"),
  "zip_sha256": "$(sha256 "$ZIP_PATH")"
}
EOF
  ok "Cached $(filesize "$CSV_PATH" | awk '{printf "%.0f MB", $1/1048576}') to $CSV_PATH"
}

# ===========================================================================
# transform — parse the flat CSV into a tidy TSV.
# Columns (tab-separated):
#   freq area_code area_name date value unit unit_mult decimals source_ref title compilation
# Only rows with a finite OBS_VALUE are kept.
# ===========================================================================
PARSE_AWK='
NR==1 { next }                      # skip header
{
  line=$0
  # Fast path: rows without a quote cannot hide a comma, so a plain split is
  # correct and far faster. Quote-aware split only for the rest.
  if (index(line,"\"")==0) { nf=split(line,F,",") } else { nf=csvsplit(line,F) }
  if (nf < 18) next
  val=trim(F[7])
  if (val=="" || val=="NaN") next
  freq=codepart(trim(F[4]))
  acode=codepart(trim(F[5])); aname=labelpart(trim(F[5]))
  date=trim(F[6])
  unit=labelpart(trim(F[8])); umult=labelpart(trim(F[9])); dec=labelpart(trim(F[12]))
  src=trim(F[13]); title=trim(F[15]); comp=trim(F[11])
  gsub(/\t/," ",aname); gsub(/\t/," ",unit); gsub(/\t/," ",src); gsub(/\t/," ",title); gsub(/\t/," ",comp)
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", \
    freq,acode,aname,date,val,unit,umult,dec,src,title,comp
}
'
cmd_transform() {
  [[ -f "$CSV_PATH" ]] || die "no cached CSV — run: $0 fetch"
  mkdir -p "$DATA_DIR"
  log "Parsing $(basename "$CSV_PATH") (quote-aware) -> $(basename "$TIDY_PATH")"
  run_awk "$PARSE_AWK" "$CSV_PATH" > "$TIDY_PATH"
  local rows areas
  rows=$(wc -l < "$TIDY_PATH" | tr -d ' ')
  areas=$(cut -f2 "$TIDY_PATH" | sort -u | wc -l | tr -d ' ')
  ok "Tidy dataset: $rows observations across $areas reference areas"
}

# ===========================================================================
# report — snapshot + chart + report.md for a set of countries.
# ===========================================================================

# Emit (date<TAB>value) change-points for one area within a window, preferring
# daily series and collapsing forward-filled runs to changes only.
# args: AREA START END TIDYFILE   (START/END may be empty)
series_changepoints() {
  local area="$1" start="$2" end="$3" tidy="$4"
  run_awk '
    BEGIN { FS="\t"; area=A; sd=(S==""?-1e18:datedays(S)); ed=(E==""?1e18:datedays(E)) }
    $2!=area { next }
    { d=datedays($4); if (d=="") next; if (d<sd||d>ed) next
      if (!(d in seen) || $1=="D") { seen[d]=1; val[d]=$5 } }
    END {
      n=0; for (k in val) ks[++n]=k+0
      for (i=1;i<=n;i++) for (j=i+1;j<=n;j++) if (ks[i]>ks[j]){t=ks[i];ks[i]=ks[j];ks[j]=t}
      prev=""
      for (i=1;i<=n;i++){ k=ks[i]; v=val[k]; if (v!=prev){ print k"\t"v; prev=v } }
    }
  ' -v A="$area" -v S="$start" -v E="$end" "$tidy"
}

cmd_report() {
  local countries="US,XM,GB,JP,CH" start="" end="" label="" out="$OUT_DIR"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --countries) countries="$2"; shift 2;;
      --start) start="$2"; shift 2;;
      --end) end="$2"; shift 2;;
      --label) label="$2"; shift 2;;
      --out) out="$2"; shift 2;;
      --help|-h) report_help; return 0;;
      *) die "report: unknown arg $1";;
    esac
  done
  [[ -f "$TIDY_PATH" ]] || { log "tidy not found — running transform first"; cmd_transform; }
  need convert
  mkdir -p "$out"
  local pfx=""; [[ -n "$label" ]] && pfx="${label}_"
  local png="$out/${pfx}policy_rates.png"
  local csv="$out/${pfx}summary.csv"
  local json="$out/${pfx}summary.json"
  local md="$out/${pfx}report.md"
  local asof="${end:-$(date -u +%Y-%m-%d)}"

  log "$EURO_AREA_NOTE"
  log "Building snapshot for: $countries  (window: ${start:-min}..${asof})"

  local tmp; tmp="$(mktemp -d)"; _CLEANUP+=("$tmp")

  echo "area_code,area_name,as_of,latest_rate,last_change_date,change,unit,unit_mult,decimals,source_ref,title" > "$csv"
  local json_rows="" series_list=""

  local oldifs="$IFS"; IFS=','; set -- $countries; IFS="$oldifs"
  local area
  for area in "$@"; do
    area="$(printf '%s' "$area" | tr 'a-z' 'A-Z' | tr -d ' ')"
    [[ -z "$area" ]] && continue
    if [[ "$area" == "EA" || "$area" == "EU" ]]; then log "note: '$area' -> 'XM' (euro area)"; area="XM"; fi
    series_changepoints "$area" "$start" "$end" "$TIDY_PATH" > "$tmp/$area.tsv"
    if [[ ! -s "$tmp/$area.tsv" ]]; then log "no data for $area in window — skipping"; continue; fi
    series_list="$series_list $area"

    local latest_date latest_val prev_val change last_change nlines
    nlines=$(wc -l < "$tmp/$area.tsv" | tr -d ' ')
    latest_date="$(tail -n1 "$tmp/$area.tsv" | cut -f1)"
    latest_val="$(tail -n1 "$tmp/$area.tsv" | cut -f2)"
    last_change="$latest_date"
    if [[ "$nlines" -ge 2 ]]; then
      prev_val="$(tail -n2 "$tmp/$area.tsv" | head -n1 | cut -f2)"
      change="$(awk -v a="$latest_val" -v b="$prev_val" 'BEGIN{printf "%+.4g", a-b}')"
    else
      change="n/a"
    fi
    # convert change-point day-number back to a date for the snapshot
    last_change="$(awk -v d="$latest_date" 'BEGIN{
      days=d+719468; z=days; era=int((z>=0?z:z-146096)/146097); doe=z-era*146097
      yoe=int((doe-int(doe/1460)+int(doe/36524)-int(doe/146096))/365)
      y=yoe+era*400; doy=doe-(365*yoe+int(yoe/4)-int(yoe/100)); mp=int((5*doy+2)/153)
      dd=doy-int((153*mp+2)/5)+1; mm=mp+(mp<10?3:-9); y+=(mm<=2)
      printf "%04d-%02d-%02d", y, mm, dd }')"

    local meta aname unit umult dec src title comp
    meta="$(run_awk 'BEGIN{FS="\t"} $2==A{name=$3;u=$6;m=$7;d=$8;s=$9;t=$10;c=$11} END{printf "%s\t%s\t%s\t%s\t%s\t%s\t%s",name,u,m,d,s,t,c}' -v A="$area" "$TIDY_PATH")"
    IFS=$'\t' read -r aname unit umult dec src title comp <<< "$meta"

    printf '%s,"%s",%s,%s,%s,%s,"%s","%s","%s","%s","%s"\n' \
      "$area" "$aname" "$asof" "$latest_val" "$last_change" "$change" \
      "$unit" "$umult" "$dec" "$src" "$title" >> "$csv"

    json_rows="${json_rows}  {\"area_code\":\"$area\",\"area_name\":\"$(json_esc "$aname")\",\"as_of\":\"$asof\",\"latest_rate\":$latest_val,\"last_change_date\":\"$last_change\",\"change\":\"$change\",\"unit\":\"$(json_esc "$unit")\",\"unit_mult\":\"$(json_esc "$umult")\",\"decimals\":\"$(json_esc "$dec")\",\"source_ref\":\"$(json_esc "$src")\",\"title\":\"$(json_esc "$title")\"},
"
  done
  [[ -n "$series_list" ]] || die "no data for any requested country in window"

  { echo "["; printf '%s' "$json_rows" | sed '$ s/,[[:space:]]*$//'; echo "]"; } > "$json"

  chart_png "$png" "$tmp" $series_list
  ok "Wrote $png"
  write_report_md "$md" "$png" "$csv" "$countries" "$start" "$asof" "$tmp" $series_list
  ok "Wrote $csv, $json, $md"

  echo >&2
  log "Terminal preview:"
  chart_ascii "$tmp" $series_list
  inline_image "$png" || true
}

json_esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

report_help() {
  cat <<EOF
Usage: $0 report [options]

  --countries "US,XM,GB,JP,CH"   Comma-separated REF_AREA codes. $EURO_AREA_NOTE
  --start YYYY-MM-DD             Window start (default: dataset start).
  --end   YYYY-MM-DD             Window end + snapshot 'as of' date (default: today).
  --out DIR                      Output directory (default: $OUT_DIR).
  --label PREFIX                 Filename prefix, to keep variants side by side.

Writes <out>/summary.csv, summary.json, policy_rates.png, report.md and draws
an ASCII chart in the terminal.
EOF
}

# --- Chart: PNG via ImageMagick MVG ----------------------------------------
PALETTE=("31,119,180" "214,39,40" "44,160,44" "148,103,189" "255,127,14" "23,190,207")

chart_png() {
  local png="$1" tmp="$2"; shift 2
  local areas=("$@")
  local W=1100 H=560 L=70 R=30 T=50 B=60
  local PW=$((W-L-R)) PH=$((H-T-B))

  local files=(); local a
  for a in "${areas[@]}"; do files+=("$tmp/$a.tsv"); done

  local bounds
  bounds="$(cat "${files[@]}" | run_awk '
    BEGIN{FS="\t";dmin=1e18;dmax=-1e18;vmin=1e18;vmax=-1e18}
    {d=$1+0; v=$2+0; if(d<dmin)dmin=d; if(d>dmax)dmax=d; if(v<vmin)vmin=v; if(v>vmax)vmax=v}
    END{ if(vmin==vmax){vmin-=1;vmax+=1}; pad=(vmax-vmin)*0.08; printf "%d %d %.4f %.4f", dmin, dmax, vmin-pad, vmax+pad }')"
  local dmin dmax vmin vmax
  read -r dmin dmax vmin vmax <<< "$bounds"
  [[ "$dmax" -gt "$dmin" ]] || dmax=$((dmin+1))

  local mvg="$tmp/draw.mvg"
  {
    echo "fill white rectangle 0,0 $W,$H"
    run_awk 'BEGIN{
      for(i=0;i<=5;i++){ v=VMIN+(VMAX-VMIN)*i/5
        y=T+PH-(v-VMIN)/(VMAX-VMIN)*PH
        printf "stroke \"#e6e6e6\" stroke-width 1 line %d,%.1f %d,%.1f\n", L, y, L+PW, y
        printf "stroke none fill \"#333333\" font-size 13 text %d,%.1f \"%.2f\"\n", 10, y+4, v } }' \
      -v VMIN="$vmin" -v VMAX="$vmax" -v T="$T" -v PH="$PH" -v L="$L" -v PW="$PW"
    run_awk 'BEGIN{
      ny=int((DMAX-DMIN)/365.25); step=1
      if(ny>40)step=10; else if(ny>20)step=5; else if(ny>10)step=2
      y0=int(1970+DMIN/365.25)
      start=y0 - (y0%step); if(start<y0)start+=step
      for(yr=start; ; yr+=step){
        dd=(yr-1970)*365.25
        if(dd<DMIN){ continue }
        if(dd>DMAX){ break }
        x=L+(dd-DMIN)/(DMAX-DMIN)*PW
        printf "stroke \"#eeeeee\" stroke-width 1 line %.1f,%d %.1f,%d\n", x, T, x, T+PH
        printf "stroke none fill \"#333333\" font-size 13 text %.1f,%d \"%d\"\n", x-14, T+PH+22, yr } }' \
      -v DMIN="$dmin" -v DMAX="$dmax" -v T="$T" -v PH="$PH" -v L="$L" -v PW="$PW"
    echo "stroke \"#888888\" stroke-width 1 fill none rectangle $L,$T $((L+PW)),$((T+PH))"
    echo "stroke none fill \"#000000\" font-size 16 text $L,30 \"BIS policy rates (% per year) - step chart\""
  } > "$mvg"

  local i=0 ly=$((T+12))
  for a in "${areas[@]}"; do
    local rgb="${PALETTE[$((i % 6))]}"
    run_awk 'BEGIN{FS="\t"; first=1}
      { d=$1+0; v=$2+0
        x=L+(d-DMIN)/(DMAX-DMIN)*PW
        y=T+PH-(v-VMIN)/(VMAX-VMIN)*PH
        if(first){ first=0 } else {
          printf "stroke \"rgb(%s)\" stroke-width 2 fill none line %.1f,%.1f %.1f,%.1f\n", RGB, px, py, x, py
          printf "stroke \"rgb(%s)\" stroke-width 2 fill none line %.1f,%.1f %.1f,%.1f\n", RGB, x, py, x, y }
        px=x; py=y }
      END{ if(!first) printf "stroke \"rgb(%s)\" stroke-width 2 fill none line %.1f,%.1f %.1f,%.1f\n", RGB, px, py, L+PW, py }' \
      -v RGB="$rgb" -v DMIN="$dmin" -v DMAX="$dmax" -v VMIN="$vmin" -v VMAX="$vmax" \
      -v T="$T" -v PH="$PH" -v L="$L" -v PW="$PW" "$tmp/$a.tsv" >> "$mvg"
    {
      printf 'stroke none fill "rgb(%s)" rectangle %d,%d %d,%d\n' "$rgb" $((L+PW-110)) "$ly" $((L+PW-95)) $((ly+10))
      printf 'stroke none fill "#000000" font-size 13 text %d,%d "%s"\n' $((L+PW-88)) $((ly+10)) "$a"
    } >> "$mvg"
    ly=$((ly+18)); i=$((i+1))
  done

  convert -size "${W}x${H}" xc:white -draw "@$mvg" "$png" || die "convert failed"
}

# --- Chart: ASCII for the terminal (zero dependencies) ---------------------
chart_ascii() {
  local tmp="$1"; shift
  local areas=("$@")
  local i=0 a
  : > "$tmp/_ascii_in"
  for a in "${areas[@]}"; do
    awk -v IDX="$i" -F'\t' '{print IDX"\t"$1"\t"$2}' "$tmp/$a.tsv" >> "$tmp/_ascii_in"
    i=$((i+1))
  done
  local names="${areas[*]}"
  run_awk '
    BEGIN{ FS="\t"; cols=72; rows=18; split(NAMES,nm," ")
           glyph[0]="#"; glyph[1]="*"; glyph[2]="o"; glyph[3]="+"; glyph[4]="x"; glyph[5]="@"
           dmin=1e18;dmax=-1e18;vmin=1e18;vmax=-1e18; n=0 }
    { idx=$1+0; d=$2+0; v=$3+0; n++; D[n]=d; V[n]=v; I[n]=idx
      if(d<dmin)dmin=d; if(d>dmax)dmax=d; if(v<vmin)vmin=v; if(v>vmax)vmax=v }
    END{
      if(dmax<=dmin)dmax=dmin+1; if(vmax<=vmin)vmax=vmin+1
      for(r=0;r<rows;r++) for(c=0;c<cols;c++) grid[r,c]=" "
      for(k=1;k<=n;k++){
        c=int((D[k]-dmin)/(dmax-dmin)*(cols-1))
        r=int((vmax-V[k])/(vmax-vmin)*(rows-1))
        grid[r,c]=glyph[I[k]%6] }
      for(r=0;r<rows;r++){
        v=vmax-(vmax-vmin)*r/(rows-1); line=""
        for(c=0;c<cols;c++) line=line grid[r,c]
        printf "  %6.2f |%s\n", v, line }
      axis="        +"; for(c=0;c<cols;c++) axis=axis "-"; print axis
      y0=int(1970+dmin/365.25); y1=int(1970+dmax/365.25)
      printf "         %d%*d\n", y0, cols-4, y1
      key="          "
      for(i=0;i<length(nm);i++) key=key nm[i+1] "=" glyph[i%6] "  "
      print key }' -v NAMES="$names" "$tmp/_ascii_in" >&2
}

# --- Optional inline image (iTerm2 / sixel-capable terminals) ---------------
inline_image() {
  local png="$1"
  if command -v chafa >/dev/null 2>&1; then chafa --size=80x25 "$png" >&2; return 0; fi
  if command -v img2sixel >/dev/null 2>&1; then img2sixel -w 700 "$png" >&2; return 0; fi
  return 1
}

# --- report.md --------------------------------------------------------------
write_report_md() {
  local md="$1" png="$2" csv="$3" countries="$4" start="$5" asof="$6" tmp="$7"; shift 7
  local areas=("$@")
  local url downloaded zipb sha
  if [[ -f "$META_PATH" ]]; then
    url=$(grep -o '"source_url"[^,]*' "$META_PATH" | cut -d'"' -f4)
    downloaded=$(grep -o '"downloaded_utc"[^,]*' "$META_PATH" | cut -d'"' -f4)
    zipb=$(grep -o '"zip_bytes"[^,]*' "$META_PATH" | grep -o '[0-9]*')
    sha=$(grep -o '"zip_sha256"[^,}]*' "$META_PATH" | cut -d'"' -f4)
  fi
  {
    echo "# BIS Policy Rate Monitor — Report"
    echo
    echo "_Generated $(now_utc) · snapshot as of **$asof** · window from **${start:-dataset start}**._"
    echo
    echo "## Latest snapshot"
    echo
    echo "| Area | Name | Latest rate (%) | Last change | Δ vs prev | Unit | Decimals | Source |"
    echo "|------|------|----------------:|-------------|----------:|------|---------:|--------|"
    tail -n +2 "$csv" | run_awk 'BEGIN{FS=","}
      { n=csvsplit($0,F); printf "| %s | %s | %s | %s | %s | %s | %s | %s |\n", F[1],F[2],F[4],F[5],F[6],F[7],F[9],F[10] }'
    echo
    echo "## Chart"
    echo
    echo "![Policy rates step chart]($(basename "$png"))"
    echo
    echo "_Step chart: policy rates are forward-filled (a rate holds until it changes), so the lines"
    echo "step rather than slope. ${EURO_AREA_NOTE}_"
    echo
    echo "## Series definitions & notes"
    echo
    local a
    for a in "${areas[@]}"; do
      local meta name title src comp
      meta="$(run_awk 'BEGIN{FS="\t"} $2==A{name=$3;t=$10;s=$9;c=$11} END{printf "%s\t%s\t%s\t%s",name,t,s,c}' -v A="$a" "$TIDY_PATH")"
      IFS=$'\t' read -r name title src comp <<< "$meta"
      echo "**$a — $name**  "
      [[ -n "$title" ]] && echo "_${title}_  "
      [[ -n "$src" ]] && echo "Source: $src  "
      [[ -n "$comp" ]] && echo "Definition: $comp  "
      echo
    done
    echo "## Provenance"
    echo
    echo "- **Source:** ${url:-$BULK_URL}"
    echo "- **Downloaded:** ${downloaded:-n/a}"
    echo "- **Zip size:** ${zipb:-n/a} bytes"
    echo "- **Zip SHA-256:** \`${sha:-n/a}\`"
    echo
    echo "Data: BIS Data Portal — _Central bank policy rates_ (topic CBPOL). Built by \`policy-rate-monitor.sh\` (Bash)."
  } > "$md"
}

# ===========================================================================
# Internal subcommands used by the test suite (undocumented).
# ===========================================================================
cmd__parse()        { run_awk "$PARSE_AWK"; }                       # CSV(stdin) -> tidy
cmd__changepoints() { series_changepoints "$1" "${2:-}" "${3:-}" "${4:-/dev/stdin}"; }

# ===========================================================================
# Dispatch
# ===========================================================================
usage() {
  cat <<EOF
Policy Rate Monitor (Bash) — BIS central bank policy rates.

Commands:
  fetch [--force]                 Download + cache the bulk CSV (with provenance).
  transform                       Parse the quote-aware flat CSV into tidy TSV.
  report [options]                Snapshot + chart + report.md (see: report --help).

Quick start:
  $0 fetch
  $0 transform
  $0 report --countries "US,XM,GB,JP,CH" --start 2015-01-01

$EURO_AREA_NOTE
EOF
}

main() {
  [[ $# -ge 1 ]] || { usage; exit 0; }
  local cmd="$1"; shift || true
  case "$cmd" in
    fetch)          cmd_fetch "$@";;
    transform)      cmd_transform "$@";;
    report)         cmd_report "$@";;
    _parse)         cmd__parse "$@";;
    _changepoints)  cmd__changepoints "$@";;
    -h|--help|help) usage;;
    *) die "unknown command: $cmd (try --help)";;
  esac
}
main "$@"
