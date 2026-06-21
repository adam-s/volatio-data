#!/bin/bash
#
# Download Options Data from Massive S3 (2025)
#
# This script downloads all options data (minute_aggs and trades) from
# Massive/Polygon's S3 flat files for 2025.
#
# Usage: ./download-options-2025.sh
#
# Prerequisites:
#   - AWS CLI installed (brew install awscli)
#   - Environment variables set (or source them below)
#
# Environment Variables Required:
#   - MASSIVE_S3_ACCESS_KEY_ID
#   - MASSIVE_S3_SECRET_ACCESS_KEY
#
# Data Size Warning: Options data is MUCH larger than stocks!
#   - Minute aggs: ~50-200 MB per day compressed
#   - Trades: ~500 MB - 2 GB per day compressed
#

set -e  # Exit on error

# =============================================================================
# Configuration
# =============================================================================

BUCKET="flatfiles"
ENDPOINT="https://files.massive.com"
DATA_DIR="$HOME/Projects/volatio-data/options"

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
        echo "  [SKIP] Already exists: $local_path"
        return 0
    fi
    
    # Create directory if needed
    mkdir -p "$(dirname "$local_path")"
    
    echo "  [DOWNLOAD] $s3_path"
    aws s3 cp "s3://${BUCKET}/${s3_path}" "$local_path" \
        --endpoint-url "$ENDPOINT" \
        --no-progress \
        2>&1 || {
            echo "  [ERROR] Failed to download $s3_path"
            return 1
        }
}

download_month() {
    local data_type="$1"  # minute_aggs or trades
    local year="$2"
    local month="$3"      # 01-12
    
    local s3_prefix="us_options_opra/${data_type}_v1/${year}/${month}/"
    local local_dir="${DATA_DIR}/${data_type}/${year}/${month}"
    
    echo ""
    echo "=== Downloading ${data_type} for ${year}-${month} ==="
    
    # List files in this month
    local files=$(aws s3 ls "s3://${BUCKET}/${s3_prefix}" \
        --endpoint-url "$ENDPOINT" 2>/dev/null | awk '{print $4}' || true)
    
    if [ -z "$files" ]; then
        echo "  No files found for ${year}-${month}"
        return 0
    fi
    
    local count=0
    local total=$(echo "$files" | wc -l | tr -d ' ')
    
    for file in $files; do
        ((count++)) || true
        echo "  [$count/$total] $file"
        download_file "${s3_prefix}${file}" "${local_dir}/${file}"
    done
    
    echo "  Completed: $count files"
}

# =============================================================================
# Main Download Logic
# =============================================================================

echo "=============================================="
echo "Options Data Downloader (2025)"
echo "=============================================="
echo ""
echo "Endpoint: $ENDPOINT"
echo "Bucket: $BUCKET"
echo "Data Dir: $DATA_DIR"
echo ""

# Determine which months to download (January 2025 onwards)
# Only download months that have passed
CURRENT_MONTH=$(date +%m)
CURRENT_YEAR=$(date +%Y)

# Calculate months to download
MONTHS_TO_DOWNLOAD=()
for month in 01 02 03 04 05 06 07 08 09 10 11 12; do
    if [ "$CURRENT_YEAR" -gt 2025 ] || \
       ([ "$CURRENT_YEAR" -eq 2025 ] && [ "${month#0}" -le "${CURRENT_MONTH#0}" ]); then
        MONTHS_TO_DOWNLOAD+=("$month")
    fi
done

echo "Months to download: ${MONTHS_TO_DOWNLOAD[*]}"
echo ""

# Download minute aggregates first (smaller files)
echo ""
echo "======================================"
echo "Part 1: MINUTE AGGREGATES"
echo "======================================"

for month in "${MONTHS_TO_DOWNLOAD[@]}"; do
    download_month "minute_aggs" "2025" "$month"
done

# Download trades (larger files)
echo ""
echo "======================================"
echo "Part 2: TRADES"
echo "======================================"

for month in "${MONTHS_TO_DOWNLOAD[@]}"; do
    download_month "trades" "2025" "$month"
done

# =============================================================================
# Summary
# =============================================================================

echo ""
echo "======================================"
echo "DOWNLOAD COMPLETE"
echo "======================================"
echo ""

# Calculate totals
MINUTE_AGG_COUNT=$(find "$DATA_DIR/minute_aggs/2025" -name "*.csv.gz" 2>/dev/null | wc -l | tr -d ' ')
TRADES_COUNT=$(find "$DATA_DIR/trades/2025" -name "*.csv.gz" 2>/dev/null | wc -l | tr -d ' ')

MINUTE_AGG_SIZE=$(du -sh "$DATA_DIR/minute_aggs/2025" 2>/dev/null | cut -f1 || echo "0")
TRADES_SIZE=$(du -sh "$DATA_DIR/trades/2025" 2>/dev/null | cut -f1 || echo "0")

echo "Minute Aggs: $MINUTE_AGG_COUNT files ($MINUTE_AGG_SIZE)"
echo "Trades: $TRADES_COUNT files ($TRADES_SIZE)"
echo ""
echo "Data stored in: $DATA_DIR"
