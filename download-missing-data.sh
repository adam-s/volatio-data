#!/bin/bash
#
# Download Missing Market Data (Dec 2025 - Feb 2026)
#
# Based on database analysis:
#   - Stocks minute_bars: last data 2026-01-21, need Jan 22+ and Feb
#   - Options minute_aggs: last data 2025-12-26, need Dec 27+ and all Jan/Feb 2026
#   - Options trades: last data 2025-12-26, need Dec 27+ and all Jan/Feb 2026
#
# Usage: ./download-missing-data.sh
#

set -e

# =============================================================================
# Configuration
# =============================================================================

BUCKET="flatfiles"
ENDPOINT="https://files.massive.com"
DATA_DIR="$HOME/Projects/volatio-data"

# Source credentials from .env if not set
if [ -z "$MASSIVE_S3_ACCESS_KEY_ID" ]; then
    if [ -f "$HOME/Projects/volatio/.env" ]; then
        export $(grep -E '^MASSIVE_S3_' "$HOME/Projects/volatio/.env" | xargs)
    fi
fi

# Verify credentials
if [ -z "$MASSIVE_S3_ACCESS_KEY_ID" ] || [ -z "$MASSIVE_S3_SECRET_ACCESS_KEY" ]; then
    echo "ERROR: MASSIVE_S3_ACCESS_KEY_ID and MASSIVE_S3_SECRET_ACCESS_KEY must be set"
    echo "Make sure they are in ~/Projects/volatio/.env"
    exit 1
fi

# Set AWS credentials for this session
export AWS_ACCESS_KEY_ID="$MASSIVE_S3_ACCESS_KEY_ID"
export AWS_SECRET_ACCESS_KEY="$MASSIVE_S3_SECRET_ACCESS_KEY"

# =============================================================================
# Create Directory Structure
# =============================================================================

echo "=============================================="
echo "Creating directory structure..."
echo "=============================================="

# Stocks
mkdir -p "$DATA_DIR/stocks/minute_aggs/2026/01"
mkdir -p "$DATA_DIR/stocks/minute_aggs/2026/02"

# Options - December 2025
mkdir -p "$DATA_DIR/options/minute_aggs/2025/12"
mkdir -p "$DATA_DIR/options/trades/2025/12"

# Options - January 2026
mkdir -p "$DATA_DIR/options/minute_aggs/2026/01"
mkdir -p "$DATA_DIR/options/trades/2026/01"

# Options - February 2026
mkdir -p "$DATA_DIR/options/minute_aggs/2026/02"
mkdir -p "$DATA_DIR/options/trades/2026/02"

echo "Done."

# =============================================================================
# Download Functions
# =============================================================================

download_month() {
    local data_type="$1"   # us_stocks_sip or us_options_opra
    local file_type="$2"   # minute_aggs_v1 or trades_v1
    local year="$3"
    local month="$4"
    local local_subdir="$5"  # stocks or options
    local local_type="$6"    # minute_aggs or trades

    local s3_path="s3://${BUCKET}/${data_type}/${file_type}/${year}/${month}/"
    local local_path="${DATA_DIR}/${local_subdir}/${local_type}/${year}/${month}/"

    echo ""
    echo ">>> Syncing ${data_type}/${file_type} for ${year}-${month}"
    echo "    S3: $s3_path"
    echo "    Local: $local_path"

    aws s3 sync "$s3_path" "$local_path" \
        --endpoint-url "$ENDPOINT" \
        --only-show-errors

    local count=$(find "$local_path" -name "*.csv.gz" 2>/dev/null | wc -l | tr -d ' ')
    echo "    Files: $count"
}

# =============================================================================
# Main Download
# =============================================================================

echo ""
echo "=============================================="
echo "DOWNLOADING MISSING MARKET DATA"
echo "=============================================="
echo ""
echo "Endpoint: $ENDPOINT"
echo "Data Dir: $DATA_DIR"
echo "Start Time: $(date)"
echo ""

# -----------------------------------------------------------------------------
# PART 1: STOCKS MINUTE AGGS (Jan-Feb 2026)
# -----------------------------------------------------------------------------

echo ""
echo "======================================"
echo "PART 1: STOCKS MINUTE AGGREGATES"
echo "======================================"

download_month "us_stocks_sip" "minute_aggs_v1" "2026" "01" "stocks" "minute_aggs"
download_month "us_stocks_sip" "minute_aggs_v1" "2026" "02" "stocks" "minute_aggs"

# -----------------------------------------------------------------------------
# PART 2: OPTIONS MINUTE AGGS (Dec 2025, Jan-Feb 2026)
# -----------------------------------------------------------------------------

echo ""
echo "======================================"
echo "PART 2: OPTIONS MINUTE AGGREGATES"
echo "======================================"

download_month "us_options_opra" "minute_aggs_v1" "2025" "12" "options" "minute_aggs"
download_month "us_options_opra" "minute_aggs_v1" "2026" "01" "options" "minute_aggs"
download_month "us_options_opra" "minute_aggs_v1" "2026" "02" "options" "minute_aggs"

# -----------------------------------------------------------------------------
# PART 3: OPTIONS TRADES (Dec 2025, Jan-Feb 2026)
# -----------------------------------------------------------------------------

echo ""
echo "======================================"
echo "PART 3: OPTIONS TRADES"
echo "======================================"

download_month "us_options_opra" "trades_v1" "2025" "12" "options" "trades"
download_month "us_options_opra" "trades_v1" "2026" "01" "options" "trades"
download_month "us_options_opra" "trades_v1" "2026" "02" "options" "trades"

# =============================================================================
# Summary
# =============================================================================

echo ""
echo "=============================================="
echo "DOWNLOAD COMPLETE"
echo "=============================================="
echo ""
echo "End Time: $(date)"
echo ""

echo "Stocks minute_aggs:"
du -sh "$DATA_DIR/stocks/minute_aggs/2026/"* 2>/dev/null || echo "  (none)"

echo ""
echo "Options minute_aggs:"
du -sh "$DATA_DIR/options/minute_aggs/2025/12" 2>/dev/null || echo "  (none)"
du -sh "$DATA_DIR/options/minute_aggs/2026/"* 2>/dev/null || echo "  (none)"

echo ""
echo "Options trades:"
du -sh "$DATA_DIR/options/trades/2025/12" 2>/dev/null || echo "  (none)"
du -sh "$DATA_DIR/options/trades/2026/"* 2>/dev/null || echo "  (none)"

echo ""
echo "Total data size:"
du -sh "$DATA_DIR/stocks" "$DATA_DIR/options" 2>/dev/null || echo "  (calculating...)"

echo ""
echo "=============================================="
echo "NEXT STEP: Import data into database"
echo "=============================================="
