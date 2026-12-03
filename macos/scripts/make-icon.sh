#!/usr/bin/env bash
#
# Regenerate AppIcon.icns from the shared MediaInfoViewer SVG.
#
# sips rasterises the SVG at its intrinsic 256 px and upscales larger sizes;
# this keeps one vector source of truth for all three platform ports without
# adding an SVG rendering dependency to the build.

set -euo pipefail

cd "$(dirname "$0")/.."

SVG="../MediaInfoViewer/MediaInfoViewer.svg"
OUT="AppIcon.icns"

if [ ! -f "$SVG" ]; then
    echo "error: icon source not found: $SVG" >&2
    exit 1
fi

for tool in sips iconutil; do
    command -v "$tool" >/dev/null || {
        echo "error: $tool is required (Xcode command line tools)" >&2
        exit 1
    }
done

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mediainfoviewer-icon.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

ICONSET="$WORK_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"

make_png() {
    local size="$1"
    local output="$2"
    sips -s format png -z "$size" "$size" "$SVG" --out "$output" >/dev/null
}

make_png 16   "$ICONSET/icon_16x16.png"
make_png 32   "$ICONSET/icon_16x16@2x.png"
make_png 32   "$ICONSET/icon_32x32.png"
make_png 64   "$ICONSET/icon_32x32@2x.png"
make_png 128  "$ICONSET/icon_128x128.png"
make_png 256  "$ICONSET/icon_128x128@2x.png"
make_png 256  "$ICONSET/icon_256x256.png"
make_png 512  "$ICONSET/icon_256x256@2x.png"
make_png 512  "$ICONSET/icon_512x512.png"
make_png 1024 "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o "$OUT"
echo "Wrote $OUT"
