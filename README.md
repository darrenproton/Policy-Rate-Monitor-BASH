# Policy Rate Monitor (Bash)

A small command-line tool that downloads a BIS bulk CSV dataset, extracts it, and prints a
quick summary. Bash implementation.

## Requirements

`bash`, `curl`, `unzip`, `awk` (standard on Linux/macOS).

## Usage

```bash
./policy-rate-monitor.sh          # download (if needed), extract, and report
./policy-rate-monitor.sh --force  # force a fresh re-download
./policy-rate-monitor.sh --help   # show help
```

## Configuration

Override the defaults with environment variables:

| Variable   | Default                                                        | Meaning                          |
|------------|----------------------------------------------------------------|----------------------------------|
| `DATA_URL` | BIS central bank policy rates bulk CSV (`WS_CBPOL_csv_flat.zip`) | The dataset zip to fetch         |
| `WORK_DIR` | `./data`                                                       | Where to download and extract    |

Example:

```bash
DATA_URL="https://data.bis.org/static/bulk/WS_CBPOL_csv_flat.zip" \
WORK_DIR=/tmp/prm \
./policy-rate-monitor.sh
```
