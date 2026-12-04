#!/bin/bash
# Download all CrackAB images and rewrite test HTML files to use local paths
# macOS compatible — run from the act-math-site directory: ./download-images.sh

set -e

SITE_DIR="$(cd "$(dirname "$0")" && pwd)"
IMG_DIR="$SITE_DIR/images/tests"
URL_LIST="/tmp/crackab_urls.txt"
FAILED_LOG="/tmp/crackab_failed.txt"

echo "=== CrackAB Image Migration ==="
echo ""

# Step 1: Extract all unique image URLs (macOS grep — no -P flag)
echo "[1/4] Extracting image URLs from test files..."
grep -oE 'src="https://www\.crackab\.com/[^"]*"' "$SITE_DIR"/test*.html \
  | sed 's/.*src="//; s/"$//' | sort -u > "$URL_LIST"

TOTAL=$(wc -l < "$URL_LIST" | tr -d ' ')
echo "  Found $TOTAL unique images"

# Step 2: Create directory and download
mkdir -p "$IMG_DIR"
echo ""
echo "[2/4] Downloading $TOTAL images (10 parallel)..."
echo "  This may take a few minutes..."

> "$FAILED_LOG"

download_image() {
  local url="$1"
  local img_dir="$2"
  local fail_log="$3"
  # Flatten URL path to filename
  # https://www.crackab.com/image/tests/6/00094.jpg -> image-tests-6-00094.jpg
  local filename=$(echo "$url" | sed 's|https://www.crackab.com/||; s|/|-|g')
  local outpath="$img_dir/$filename"

  if [ -f "$outpath" ]; then
    return 0
  fi

  if curl -sL --max-time 30 -o "$outpath" "$url" 2>/dev/null; then
    local size=$(stat -f%z "$outpath" 2>/dev/null || echo 0)
    if [ "$size" -lt 100 ]; then
      rm -f "$outpath"
      echo "$url" >> "$fail_log"
    fi
  else
    rm -f "$outpath"
    echo "$url" >> "$fail_log"
  fi
}

export -f download_image

# Download with xargs parallel
cat "$URL_LIST" | xargs -P 10 -I {} bash -c 'download_image "$1" "$2" "$3"' _ {} "$IMG_DIR" "$FAILED_LOG"

DOWNLOADED=$(find "$IMG_DIR" -type f | wc -l | tr -d ' ')
FAILED=$(wc -l < "$FAILED_LOG" 2>/dev/null | tr -d ' ')
echo "  Downloaded: $DOWNLOADED"
echo "  Failed: $FAILED"

if [ "$FAILED" -gt "0" ]; then
  echo "  Failed URLs saved to: $FAILED_LOG"
fi

# Step 3: Rewrite HTML files using python3 (reliable cross-platform)
echo ""
echo "[3/4] Rewriting test HTML files to use local paths..."

python3 -c "
import re, glob, os

site_dir = '$SITE_DIR'
count = 0

for f in sorted(glob.glob(os.path.join(site_dir, 'test*.html'))):
    with open(f, 'r') as fh:
        content = fh.read()

    def replace_url(m):
        url = m.group(1)
        # Strip domain to get path
        path = url.replace('https://www.crackab.com/', '')
        # Flatten slashes to dashes
        filename = path.replace('/', '-')
        return 'src=\"images/tests/' + filename + '\"'

    new_content = re.sub(r'src=\"(https://www\.crackab\.com/[^\"]+)\"', replace_url, content)

    if new_content != content:
        with open(f, 'w') as fh:
            fh.write(new_content)
        count += 1

print(f'  Rewrote {count} test files')
"

# Step 4: Summary
echo ""
echo "[4/4] Summary"
IMG_SIZE=$(du -sh "$IMG_DIR" | cut -f1)
REPO_SIZE=$(du -sh "$SITE_DIR" | cut -f1)
echo "  Images folder: $IMG_SIZE"
echo "  Total repo: $REPO_SIZE"
echo ""

if [ "$FAILED" -gt "0" ]; then
  echo "WARNING: $FAILED images failed to download."
  echo "Check $FAILED_LOG for the list."
  echo ""
fi

echo "Done! Next steps:"
echo "  1. Open a test page in browser to verify images load"
echo "  2. git add -A && git commit -m 'Self-host all CrackAB images locally'"
echo "  3. git push origin main"
