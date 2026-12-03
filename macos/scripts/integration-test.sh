#!/usr/bin/env bash
#
# End-to-end CLI test for the native macOS port. Generates real media with
# ffmpeg, runs the release binary, and checks the seven-column TSV output plus
# the HLS/.ts skipping rules.
#
#   make test
#   MIV_BINARY=.build/release/MediaInfoViewer ./scripts/integration-test.sh

set -euo pipefail

cd "$(dirname "$0")/.."

export PATH="/opt/homebrew/bin:/usr/local/bin:/opt/local/bin:$PATH"

BIN="${MIV_BINARY:-.build/release/MediaInfoViewer}"

for tool in ffmpeg ffprobe; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "SKIP: $tool not found (install FFmpeg to run the integration test)"
        exit 0
    fi
done

if [ ! -x "$BIN" ]; then
    echo "==> building $BIN"
    swift build -c release >/dev/null
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mediainfoviewer-test.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

INPUT="$TMP_DIR/input"
mkdir -p "$INPUT/sub"

echo "==> generating test media"
ffmpeg -nostdin -v error \
    -f lavfi -i "testsrc=size=320x240:rate=25" \
    -f lavfi -i "sine=frequency=440:sample_rate=44100" \
    -t 1.2 -c:v mpeg4 -pix_fmt yuv420p -c:a aac -shortest \
    "$INPUT/sample.mp4"

ffmpeg -nostdin -v error \
    -f lavfi -i "sine=frequency=880:sample_rate=48000" \
    -t 0.8 -c:a aac "$INPUT/song.m4a"

ffmpeg -nostdin -v error \
    -f lavfi -i "testsrc=size=160x120:rate=25" \
    -t 0.5 -c:v mpeg2video "$INPUT/segment.ts"

printf '#EXTM3U\n#EXT-X-VERSION:3\n' > "$INPUT/playlist.m3u8"
printf 'plain text, not media\n' > "$INPUT/notes.txt"
printf 'hidden\n' > "$INPUT/.hidden.mp4"
cp "$INPUT/sample.mp4" "$INPUT/sub/nested.mp4"

echo "==> scanning a folder (startup-style top-level scan)"
"$BIN" "$INPUT" > "$TMP_DIR/out.tsv"

awk -F'\t' 'NF != 7 { print "bad TSV row: " $0; exit 1 }' "$TMP_DIR/out.tsv"

if grep -q $'\r' "$TMP_DIR/out.tsv"; then
    echo "FAIL: CLI output contains CR characters" >&2
    exit 1
fi

row_count="$(wc -l < "$TMP_DIR/out.tsv" | tr -d ' ')"
if [ "$row_count" -ne 2 ]; then
    echo "FAIL: expected 2 media rows, got $row_count" >&2
    cat "$TMP_DIR/out.tsv" >&2
    exit 1
fi

for forbidden in segment.ts playlist.m3u8 notes.txt .hidden.mp4 nested.mp4; do
    if grep -Fq "$forbidden" "$TMP_DIR/out.tsv"; then
        echo "FAIL: unexpected row for $forbidden" >&2
        cat "$TMP_DIR/out.tsv" >&2
        exit 1
    fi
done

video_line="$(grep -F 'sample.mp4' "$TMP_DIR/out.tsv")"
IFS=$'\t' read -r v_name v_type v_codec v_duration v_res v_fps v_bitrate <<< "$video_line"

[ "$v_name" = "sample.mp4" ] || { echo "FAIL: video name: $v_name" >&2; exit 1; }
[ "$v_type" = "Video" ] || { echo "FAIL: video type: $v_type" >&2; exit 1; }
[ "$v_codec" = "mpeg4" ] || { echo "FAIL: video codec: $v_codec" >&2; exit 1; }
[ "$v_res" = "320 x 240" ] || { echo "FAIL: video resolution: $v_res" >&2; exit 1; }
[ "$v_fps" = "25.00 fps" ] || { echo "FAIL: video fps: $v_fps" >&2; exit 1; }
[[ "$v_duration" =~ ^00:00:01\.[0-9]{3}$ ]] || {
    echo "FAIL: video duration: $v_duration" >&2
    exit 1
}
[[ "$v_bitrate" == *" kbps" ]] || { echo "FAIL: video bitrate: $v_bitrate" >&2; exit 1; }

audio_line="$(grep -F 'song.m4a' "$TMP_DIR/out.tsv")"
IFS=$'\t' read -r a_name a_type a_codec a_duration a_res a_fps a_bitrate <<< "$audio_line"

[ "$a_name" = "song.m4a" ] || { echo "FAIL: audio name: $a_name" >&2; exit 1; }
[ "$a_type" = "Audio" ] || { echo "FAIL: audio type: $a_type" >&2; exit 1; }
[ "$a_codec" = "aac" ] || { echo "FAIL: audio codec: $a_codec" >&2; exit 1; }
[ "$a_res" = "48000 Hz" ] || { echo "FAIL: audio sample rate: $a_res" >&2; exit 1; }
[ "$a_fps" = "1 ch" ] || { echo "FAIL: audio channels: $a_fps" >&2; exit 1; }

echo "==> scanning loose files with an .m3u8 in the same batch"
"$BIN" "$INPUT/segment.ts" "$INPUT/playlist.m3u8" "$INPUT/sample.mp4" \
    > "$TMP_DIR/loose.tsv"

if grep -Fq 'segment.ts' "$TMP_DIR/loose.tsv"; then
    echo "FAIL: loose .ts was not skipped in a batch containing .m3u8" >&2
    exit 1
fi
grep -Fq 'sample.mp4' "$TMP_DIR/loose.tsv" || {
    echo "FAIL: loose .mp4 missing from output" >&2
    exit 1
}

echo "==> scanning a loose .ts without a playlist"
"$BIN" "$INPUT/segment.ts" > "$TMP_DIR/ts.tsv"
grep -Fq 'segment.ts' "$TMP_DIR/ts.tsv" || {
    echo "FAIL: loose .ts should be scanned without a playlist" >&2
    exit 1
}

echo "==> checking CLI error handling"
set +e
"$BIN" "$TMP_DIR/does-not-exist.mp4" >/dev/null 2> "$TMP_DIR/error.txt"
missing_status=$?
set -e
[ "$missing_status" -eq 1 ] || {
    echo "FAIL: missing path exit code $missing_status (expected 1)" >&2
    exit 1
}
grep -Fq 'no such file or directory' "$TMP_DIR/error.txt" || {
    echo "FAIL: missing path warning not printed" >&2
    exit 1
}

"$BIN" --help | grep -Fq 'USAGE' || { echo "FAIL: --help output" >&2; exit 1; }
"$BIN" --version | grep -Fq 'Media Info Viewer' || {
    echo "FAIL: --version output" >&2
    exit 1
}

echo "PASS: macOS CLI integration test"
