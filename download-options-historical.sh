#!/bin/bash
#
# Download Historical Options Data from Massive S3 (2023-2024)
#
# This script downloads options data (minute_aggs and trades) from
# Massive/Polygon's S3 flat files for historical years.
#
# Usage: 
#   ./download-options-historical.sh                    # Download 2023 + 2024
#   ./download-options-historical.sh --year 2024        # Download only 2024
#   ./download-options-historical.sh --year 2023        # Download only 2023
#   ./download-options-historical.sh --type aggs        # Download only minute aggs
#   ./download-options-historical.sh --type trades      # Download only trades
#   ./download-options-historical.sh --parallel 4       # Download 4 files at once
#
# Prerequisites:
#   - AWS CLI installed (brew install awscli)
#   - Environment variables set (see .env)
#
# Data Size Warning: Options data is HUGE!
#   - 2023: ~150 GB compressed for trades, ~30 GB for aggs
#   - 2024: ~200 GB compressed for trades, ~40 GB for aggs
#

set -e  # Exit on error

# =============================================================================
# Configuration
# =============================================================================

BUCKET="flatfiles"
ENDPOINT="https://files.massive.com"
DATA_DIR="$HOME/Projects/volatio-data/options"

# Parse CLI arguments
YEAR_FILTER=""
TYPE_FILTER=""
PARALLEL_JOBS=2  # Default: download 2 files at once (safe for most connections)

while [[ "$#" -gt 0 ]]; do
    case $1 in
        --year) YEAR_FILTER="$2"; shift ;;
        --type) TYPE_FILTER="$2"; shift ;;
        --parallel) PARALLEL_JOBS="$2"; shift ;;
        *) echo "Unknown parameter: $1"; exit 1 ;;
    esac
    shift
done

# Validate arguments
if [ -n "$YEAR_FILTER" ] && [ "$YEAR_FILTER" != "2023" ] && [ "$YEAR_FILTER" != "2024" ]; then
    echo "ERROR: --year must be 2023 or 2024"
    exit 1
fi

if [ -n "$TYPE_FILTER" ] && [ "$TYPE_FILTER" != "aggs" ] && [ "$TYPE_FILTER" != "trades" ]; then
    echo "ERROR: --type must be 'aggs' or 'trades'"
    exit 1
fi

# Source credentials from .env if not set
if [ -z "$MASSIVE_S3_ACCESS_KEY_ID" ]; then
    if [ -f "$HOME/Projects/volatio/.env" ]; then
        export $(grep -E '^MASSIVE_S3_' "$HOME/Projects/volatio/.env" | xargs)
    fi
fi

# Verify credentials
if [ -z "$MASSIVE_S3_ACCESS_KEY_ID" ] || [ -z "$MASSIVE_S3_SECRET_ACCESS_KEY" ]; then
    echo "ERROR: MASSIVE_S3_ACCESS_KEY_ID and MASSIVE_S3_SECRET_ACCESS_KEY must be set"
    exit 1
fi

# Set AWS credentials for this session
export AWS_ACCESS_KEY_ID="$MASSIVE_S3_ACCESS_KEY_ID"
export AWS_SECRET_ACCESS_KEY="$MASSIVE_S3_SECRET_ACCESS_KEY"

# =============================================================================
# Helper Functions
# =============================================================================

download_file() {
    local s3_path="$1"
    local local_path="$2"
    
    if [ -f "$local_path" ]; then
        # File exists, skip
        return 0
    fi
    
    # Create directory if needed
    mkdir -p "$(dirname "$local_path")"
    
    aws s3 cp "s3://${BUCKET}/${s3_path}" "$local_path" \
        --endpoint-url "$ENDPOINT" \
        --no-progress \
        2>&1 || {
            echo "[ERROR] Failed to download $s3_path"
            return 1
        }
    
    echo "[DONE] $local_path"
}

export -f download_file
export BUCKET
export ENDPOINT

download_month_parallel() {
    local data_type="$1"  # minute_aggs or trades
    local year="$2"
    local month="$3"      # 01-12
    local jobs="$4"       # Number of parallel downloads
    
    local s3_prefix="us_options_opra/${data_type}_v1/${year}/${month}/"
    local local_dir="${DATA_DIR}/${data_type}/${year}/${month}"
    
    echo ""
    echo "════════════════════════════════════════════════════════════════"
    echo "  Downloading ${data_type} for ${year}-${month} (${jobs} parallel)"
    echo "════════════════════════════════════════════════════════════════"
    
    # List files in this month
    local files=$(aws s3 ls "s3://${BUCKET}/${s3_prefix}" \
        --endpoint-url "$ENDPOINT" 2>/dev/null | awk '{print $4}' || true)
    
    if [ -z "$files" ]; then
        echo "  No files found for ${year}-${month}"
        return 0
    fi
    
    local total=$(echo "$files" | wc -l | tr -d ' ')
    echo "  Found $total files to download"
    
    # Create a temp file with download commands
    local cmd_file=$(mktemp)
    for file in $files; do
        echo "download_file '${s3_prefix}${file}' '${local_dir}/${file}'" >> "$cmd_file"
    done
    
    # Run downloads in parallel using xargs
    cat "$cmd_file" | xargs -P "$jobs" -I {} bash -c '{}'
    
    rm "$cmd_file"
    
    echo "  ✅ Completed ${year}-${month}: $total files"
}

# =============================================================================
# Main Download Logic
# =============================================================================

echo ""
echo "══════════════════════════════════════════════════════════════════════"
echo "  HISTORICAL OPTIONS DATA DOWNLOADER (2023-2024)"
echo "══════════════════════════════════════════════════════════════════════"
echo ""
echo "  Endpoint:   $ENDPOINT"
echo "  Bucket:     $BUCKET"
echo "  Data Dir:   $DATA_DIR"
echo "  Parallel:   $PARALLEL_JOBS concurrent downloads"
echo "  Year:       ${YEAR_FILTER:-2023 + 2024}"
echo "  Type:       ${TYPE_FILTER:-all}"
echo ""

# Determine which years to download
YEARS_TO_DOWNLOAD=()
if [ -z "$YEAR_FILTER" ]; then
    YEARS_TO_DOWNLOAD=("2023" "2024")
else
    YEARS_TO_DOWNLOAD=("$YEAR_FILTER")
fi

# All months
ALL_MONTHS=(01 02 03 04 05 06 07 08 09 10 11 12)

# Data types to download
DATA_TYPES=()
if [ -z "$TYPE_FILTER" ]; then
    DATA_TYPES=("minute_aggs" "trades")
elif [ "$TYPE_FILTER" = "aggs" ]; then
    DATA_TYPES=("minute_aggs")
else
    DATA_TYPES=("trades")
fi

# Download minute aggregates first (smaller files, faster)
if [[ " ${DATA_TYPES[*]} " =~ " minute_aggs " ]]; then
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  PART 1: MINUTE AGGREGATES"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    
    for year in "${YEARS_TO_DOWNLOAD[@]}"; do
        for month in "${ALL_MONTHS[@]}"; do
            download_month_parallel "minute_aggs" "$year" "$month" "$PARALLEL_JOBS"
        done
    done
fi

# Download trades (larger files)
if [[ " ${DATA_TYPES[*]} " =~ " trades " ]]; then
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  PART 2: TRADES"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    
    for year in "${YEARS_TO_DOWNLOAD[@]}"; do
        for month in "${ALL_MONTHS[@]}"; do
            download_month_parallel "trades" "$year" "$month" "$PARALLEL_JOBS"
        done
    done
fi

# =============================================================================
# Summary
# =============================================================================

echo ""
echo "══════════════════════════════════════════════════════════════════════"
echo "  DOWNLOAD COMPLETE"
echo "══════════════════════════════════════════════════════════════════════"
echo ""

# Calculate totals
for year in "${YEARS_TO_DOWNLOAD[@]}"; do
    if [ -d "$DATA_DIR/minute_aggs/$year" ]; then
        AGG_COUNT=$(find "$DATA_DIR/minute_aggs/$year" -name "*.csv.gz" 2>/dev/null | wc -l | tr -d ' ')
        AGG_SIZE=$(du -sh "$DATA_DIR/minute_aggs/$year" 2>/dev/null | cut -f1 || echo "0")
        echo "  ${year} Minute Aggs: $AGG_COUNT files ($AGG_SIZE)"
    fi
    
    if [ -d "$DATA_DIR/trades/$year" ]; then
        TRADES_COUNT=$(find "$DATA_DIR/trades/$year" -name "*.csv.gz" 2>/dev/null | wc -l | tr -d ' ')
        TRADES_SIZE=$(du -sh "$DATA_DIR/trades/$year" 2>/dev/null | cut -f1 || echo "0")
        echo "  ${year} Trades: $TRADES_COUNT files ($TRADES_SIZE)"
    fi
done

echo ""
echo "  Data stored in: $DATA_DIR"
echo ""
echo "  Next step: Run parallel import with:"
echo "    bun run packages/market-db/scripts/import/import-options-parallel.ts"
