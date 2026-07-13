#!/bin/bash

# Rebuild all of data/ from the raw inputs by running convert_metrics.py for each
# artifact-sizes / profiles pair.
#
# Raw data no longer lives in git; it is archived as assets on the monthly
# `raw-YYYY-MM` GitHub Releases. By default this script first downloads those
# assets into raw-data/ (gitignored), then reprocesses. Pass --no-fetch to reuse
# whatever is already in raw-data/ (e.g. for an offline re-run).
#
# Usage:
#   scripts/reprocess_all.sh                 # fetch from Releases, then reprocess
#   scripts/reprocess_all.sh --no-fetch      # reprocess raw-data/ as-is
#   METRICS_REPO=oxcaml/oxcaml-metrics scripts/reprocess_all.sh   # override target

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RAW_DATA_DIR="$PROJECT_ROOT/raw-data"
OUTPUT_DIR="$PROJECT_ROOT/data"

FETCH=1
[ "${1:-}" = "--no-fetch" ] && FETCH=0

# Repo to pull raw Release assets from. Default: this repo's origin remote.
if [ -z "${METRICS_REPO:-}" ]; then
    METRICS_REPO="$(git -C "$PROJECT_ROOT" remote get-url origin 2>/dev/null \
        | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')"
fi

mkdir -p "$RAW_DATA_DIR" "$OUTPUT_DIR"

if [ "$FETCH" -eq 1 ]; then
    echo "Fetching raw assets from Releases of: $METRICS_REPO"
    # Enumerate the monthly raw-* releases and pull every asset into raw-data/.
    tags=$(gh api "repos/$METRICS_REPO/releases" --paginate --jq '.[].tag_name' \
        | grep -E '^raw-[0-9]{4}-[0-9]{2}$' || true)
    if [ -z "$tags" ]; then
        echo "  (no raw-* releases found)"
    fi
    for tag in $tags; do
        echo "  downloading assets from $tag"
        gh release download "$tag" --repo "$METRICS_REPO" --dir "$RAW_DATA_DIR" \
            --pattern 'artifact-sizes-*.csv' --pattern 'profiles-*.tar.gz' \
            --skip-existing
    done
    echo ""
fi

echo "Reprocessing all raw data..."
echo "Raw data directory: $RAW_DATA_DIR"
echo "Output directory: $OUTPUT_DIR"
echo ""

processed=0
skipped=0

# Iterate over all artifact-sizes-*.csv files
for artifact_file in "$RAW_DATA_DIR"/artifact-sizes-*.csv; do
    # Check if any files matched (avoid error if no files exist)
    [ -e "$artifact_file" ] || continue

    # Extract the identifier (part after "artifact-sizes-" and before ".csv")
    basename=$(basename "$artifact_file")
    identifier="${basename#artifact-sizes-}"
    identifier="${identifier%.csv}"

    # Construct the corresponding profiles filename
    profiles_file="$RAW_DATA_DIR/profiles-${identifier}.tar.gz"

    # Check if the profiles file exists
    if [ -f "$profiles_file" ]; then
        echo "Processing: $identifier"
        echo "  Artifact sizes: $artifact_file"
        echo "  Profiles: $profiles_file"

        # Run the conversion script
        python3 "$SCRIPT_DIR/convert_metrics.py" \
            --artifact-sizes "$artifact_file" \
            --profiles "$profiles_file" \
            --output-dir "$OUTPUT_DIR"

        processed=$((processed + 1))
        echo "  ✓ Done"
        echo ""
    else
        echo "Skipping: $identifier (no matching profiles file)"
        skipped=$((skipped + 1))
    fi
done

echo "======================================"
echo "Reprocessing complete!"
echo "Processed: $processed"
echo "Skipped: $skipped"
echo "======================================"
