#!/usr/bin/env bash
#
# Package the Linux (GTK3) MediaInfoViewer as Debian packages.
#
#   ./build-deb.sh              # build amd64 + arm64 and emit both .deb files
#   ./build-deb.sh amd64        # only amd64
#   ./build-deb.sh arm64        # only arm64
#
# Output: ../dist/mediainfoviewer_<version>_<arch>.deb
#
# The Windows build is never touched by this script.

set -euo pipefail

cd "$(dirname "$0")"

PKG_NAME="mediainfoviewer"
VERSION="${VERSION:-1.0.0}"
MAINTAINER="${MAINTAINER:-MediaInfoViewer Contributors <mediainfoviewer@localhost>}"
HOMEPAGE="${HOMEPAGE:-https://github.com/xlzhen/MediaInfoViewer}"
BUILD_ROOT="${BUILD_ROOT:-${TMPDIR:-/tmp}/mediainfoviewer-deb-build}"
DIST_DIR="../dist"

ARCHES=("$@")
if [ ${#ARCHES[@]} -eq 0 ]; then
    ARCHES=(amd64 arm64)
fi

ICON_SRC="../MediaInfoViewer/MediaInfoViewer.svg"

command -v dpkg-deb >/dev/null || { echo "dpkg-deb not found" >&2; exit 1; }

build_binary() {
    local arch="$1"
    case "$arch" in
        amd64)
            echo "==> building amd64 (native)"
            make clean >/dev/null
            make TARGET=mediainfoviewer
            ;;
        arm64)
            echo "==> building arm64 (cross)"
            command -v aarch64-linux-gnu-g++ >/dev/null || {
                echo "aarch64-linux-gnu-g++ missing: install gcc-aarch64-linux-gnu g++-aarch64-linux-gnu" >&2
                exit 1
            }
            make clean >/dev/null
            make CROSS_COMPILE=aarch64-linux-gnu- \
                 PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig \
                 TARGET=mediainfoviewer-arm64
            ;;
        *)
            echo "unsupported arch: $arch" >&2
            exit 1
            ;;
    esac
}

make_deb() {
    local arch="$1"
    local binary="$2"
    local root="$BUILD_ROOT/$PKG_NAME-$VERSION-$arch"

    echo "==> packaging $arch"
    rm -rf "$root"
    mkdir -p "$root/DEBIAN" \
             "$root/usr/bin" \
             "$root/usr/share/applications" \
             "$root/usr/share/icons/hicolor/scalable/apps" \
             "$root/usr/share/doc/$PKG_NAME"
    chmod 755 "$root" "$root/DEBIAN" "$root/usr" "$root/usr/bin" \
               "$root/usr/share" "$root/usr/share/applications" \
               "$root/usr/share/icons" "$root/usr/share/icons/hicolor" \
               "$root/usr/share/icons/hicolor/scalable" \
               "$root/usr/share/icons/hicolor/scalable/apps" \
               "$root/usr/share/doc" "$root/usr/share/doc/$PKG_NAME"

    install -m 0755 "$binary" "$root/usr/bin/$PKG_NAME"

    if [ -f "$ICON_SRC" ]; then
        install -m 0644 "$ICON_SRC" \
            "$root/usr/share/icons/hicolor/scalable/apps/$PKG_NAME.svg"
    fi

    cat > "$root/usr/share/applications/$PKG_NAME.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Media Info Viewer
Comment=Batch view audio/video parameters using ffprobe
Exec=$PKG_NAME
Icon=$PKG_NAME
Terminal=false
Categories=AudioVideo;Utility;
Keywords=ffprobe;media;video;audio;info;
EOF

    cat > "$root/usr/share/doc/$PKG_NAME/copyright" <<EOF
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: MediaInfoViewer
Source: $HOMEPAGE

Files: *
Copyright: 2026 xlzhen
License: MIT
 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the "Software"), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:
 .
 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.
 .
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
EOF

    cat > "$root/usr/share/doc/$PKG_NAME/changelog.Debian" <<EOF
$PKG_NAME ($VERSION) unstable; urgency=medium

  * Linux/GTK3 port of the Windows MediaInfoViewer.

 -- $MAINTAINER  Thu, 01 Jan 2026 00:00:00 +0000
EOF
    gzip -9 -f "$root/usr/share/doc/$PKG_NAME/changelog.Debian"

    cat > "$root/DEBIAN/control" <<EOF
Package: $PKG_NAME
Version: $VERSION
Section: utils
Priority: optional
Architecture: $arch
Maintainer: $MAINTAINER
Depends: libc6, libgcc-s1, libgtk-3-0 (>= 3.22), libstdc++6
Recommends: ffmpeg
Homepage: $HOMEPAGE
Description: Batch media parameter viewer based on ffprobe
 MediaInfoViewer scans a directory (or the files dropped onto its window),
 probes every file with the external ffprobe binary and displays the
 parameters in a sortable, multi-selectable table.
 .
 Selected rows can be copied to the clipboard as tab separated values, ready
 to be pasted into a spreadsheet.
EOF

    ( cd "$root" && find . -type f ! -path "./DEBIAN/*" -printf '%P\0' \
        | xargs -0 md5sum > DEBIAN/md5sums )

    mkdir -p "$DIST_DIR"
    local out="$DIST_DIR/${PKG_NAME}_${VERSION}_${arch}.deb"
    dpkg-deb --build --root-owner-group "$root" "$out" >/dev/null
    echo "    -> $out"
}

for arch in "${ARCHES[@]}"; do
    case "$arch" in
        amd64) binary="mediainfoviewer" ;;
        arm64) binary="mediainfoviewer-arm64" ;;
        *) echo "unsupported arch: $arch" >&2; exit 1 ;;
    esac
    build_binary "$arch"
    make_deb "$arch" "$binary"
done

echo "==> done"
ls -lh "$DIST_DIR"
