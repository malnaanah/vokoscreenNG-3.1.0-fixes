#!/usr/bin/env bash
#
# build-appimage.sh - Build a portable AppImage of the patched vokoscreenNG.
#
# The script unpacks the Debian package produced by build.sh into an AppDir,
# bundles the Qt and GStreamer libraries/plugins the application needs, and
# packs the AppDir with appimagetool into
# build/vokoscreenNG-3.1.0-fixes-x86_64.AppImage.
#
# Usage:  ./build-appimage.sh [--clean]

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"

BUILD_DIR="$HERE/build"
WORK_DIR="$BUILD_DIR/.appimage-work"
APPDIR="$WORK_DIR/AppDir"
TOOLS_DIR="$BUILD_DIR/.tools"
LOG_DIR="$BUILD_DIR/logs"
DEB="$BUILD_DIR/vokoscreen-ng_3.1.0-1_amd64.deb"
OUTPUT="$BUILD_DIR/vokoscreenNG-3.1.0-fixes-x86_64.AppImage"
APPIMAGETOOL="${APPIMAGETOOL:-$TOOLS_DIR/appimagetool-x86_64.AppImage}"
APPIMAGETOOL_URL="https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"

say() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

if [ "${1:-}" = "--clean" ]; then
    rm -rf "$WORK_DIR"
    echo "Removed $WORK_DIR"
    exit 0
fi
if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
    sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
fi

mkdir -p "$BUILD_DIR" "$TOOLS_DIR" "$LOG_DIR"

if [ ! -f "$DEB" ]; then
    say "No Debian package found, running build.sh first"
    "$HERE/build.sh"
fi
[ -f "$DEB" ] || die "missing $DEB"

if [ ! -x "$APPIMAGETOOL" ]; then
    say "Downloading appimagetool"
    curl -fL --retry 3 -o "$APPIMAGETOOL.part" "$APPIMAGETOOL_URL"
    chmod +x "$APPIMAGETOOL.part"
    mv -f "$APPIMAGETOOL.part" "$APPIMAGETOOL"
fi

say "Unpacking $(basename "$DEB") into the AppDir"
rm -rf "$WORK_DIR"
mkdir -p "$APPDIR"
dpkg-deb -x "$DEB" "$APPDIR"

###############################################################################
# Qt plugins
###############################################################################
say "Copying Qt plugins"
QT_PLUGIN_SRC="/usr/lib/x86_64-linux-gnu/qt5/plugins"
QT_PLUGIN_DST="$APPDIR/usr/lib/x86_64-linux-gnu/qt5/plugins"
mkdir -p "$QT_PLUGIN_DST"
for dir in platforms platforminputcontexts platformthemes xcbglintegrations \
           imageformats iconengines styles accessibility generic \
           mediaservice audio playlistformats printsupport egldeviceintegrations
do
    if [ -d "$QT_PLUGIN_SRC/$dir" ]; then
        cp -a "$QT_PLUGIN_SRC/$dir" "$QT_PLUGIN_DST/"
    fi
done

###############################################################################
# GStreamer plugins and scanner
###############################################################################
say "Copying GStreamer plugins"
GST_PLUGIN_SRC="/usr/lib/x86_64-linux-gnu/gstreamer-1.0"
GST_PLUGIN_DST="$APPDIR/usr/lib/x86_64-linux-gnu/gstreamer-1.0"
if [ -d "$GST_PLUGIN_SRC" ]; then
    mkdir -p "$GST_PLUGIN_DST"
    cp -a "$GST_PLUGIN_SRC"/. "$GST_PLUGIN_DST"/
fi
GST_SCANNER_SRC="/usr/lib/x86_64-linux-gnu/gstreamer1.0/gstreamer-1.0/gst-plugin-scanner"
if [ -x "$GST_SCANNER_SRC" ]; then
    mkdir -p "$APPDIR/usr/lib/x86_64-linux-gnu/gstreamer1.0/gstreamer-1.0"
    cp -a "$GST_SCANNER_SRC" \
        "$APPDIR/usr/lib/x86_64-linux-gnu/gstreamer1.0/gstreamer-1.0/"
fi

###############################################################################
# Bundle shared libraries recursively
###############################################################################
say "Bundling shared libraries"

is_excluded_lib() {
    case "$(basename "$1")" in
        ld-linux*|libc.so*|libm.so*|libmvec.so*|libdl.so*|libpthread.so*|librt.so*|\
        libresolv.so*|libutil.so*|libanl.so*|libnsl.so*|libthread_db.so*|\
        libBrokenLocale.so*|libgcc_s.so*|libstdc++.so*)
            return 0 ;;
        libGL.so*|libGLX.so*|libGLdispatch.so*|libOpenGL.so*|libEGL.so*|\
        libGLESv2.so*|libdrm.so*|libgbm.so*)
            return 0 ;;
        libX11*.so*|libXext.so*|libXau.so*|libXdmcp.so*|libXrender.so*|\
        libXfixes.so*|libXrandr.so*|libXcursor.so*|libXi.so*|libXinerama.so*|\
        libXcomposite.so*|libXdamage.so*|libXtst.so*|libSM.so*|libICE.so*)
            return 0 ;;
        libxcb*.so*|libwayland-*.so*)
            return 0 ;;
        libasound.so*|libpulse.so*|libpulse-simple.so*|libpulsecommon*|libpulse-mainloop*)
            return 0 ;;
        libsystemd.so*|libudev.so*|libselinux.so*|libmount.so*|libblkid.so*|\
        libnss_*.so*|libnspr4.so*|libdbus-1.so*|libapparmor.so*|liblzma.so*)
            return 0 ;;
    esac
    return 1
}

copy_libs_once() {
    local copied=0 elf lib base
    while IFS= read -r -d '' elf; do
        file -b "$elf" 2>/dev/null | grep -q "ELF" || continue
        while IFS= read -r lib; do
            [ -n "$lib" ] || continue
            base="$(basename "$lib")"
            is_excluded_lib "$base" && continue
            [ -e "$APPDIR/usr/lib/$base" ] && continue
            if [ -f "$lib" ]; then
                cp -L "$lib" "$APPDIR/usr/lib/$base"
                copied=$((copied + 1))
            fi
        done < <(ldd "$elf" 2>/dev/null | awk '/=> \// { print $3 } /^[[:space:]]*\// { print $1 }')
    done < <(find "$APPDIR" -type f \( -name "*.so" -o -name "*.so.*" -o -perm -u+x \) -print0)
    echo "$copied"
}

mkdir -p "$APPDIR/usr/lib"
pass=0
while :; do
    pass=$((pass + 1))
    copied="$(copy_libs_once)"
    info "pass $pass: $copied libraries copied"
    [ "$copied" -eq 0 ] && break
    [ "$pass" -ge 12 ] && break
done

###############################################################################
# AppDir metadata
###############################################################################
say "Writing AppDir metadata"

cp -a "$APPDIR/usr/share/applications/vokoscreenNG.desktop" "$APPDIR/vokoscreenNG.desktop"
sed -i 's|^Exec=.*|Exec=vokoscreenNG|' "$APPDIR/vokoscreenNG.desktop"
cp -a "$APPDIR/usr/share/icons/hicolor/256x256/apps/vokoscreenNG.png" "$APPDIR/vokoscreenNG.png"
ln -sf vokoscreenNG.png "$APPDIR/.DirIcon"

cat > "$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"

export PATH="$HERE/usr/bin:$PATH"
export LD_LIBRARY_PATH="$HERE/usr/lib:$HERE/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$HERE/usr/lib/x86_64-linux-gnu/qt5/plugins${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
export XDG_DATA_DIRS="$HERE/usr/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
export GST_PLUGIN_SYSTEM_PATH_1_0="$HERE/usr/lib/x86_64-linux-gnu/gstreamer-1.0"
export GST_PLUGIN_PATH_1_0="$HERE/usr/lib/x86_64-linux-gnu/gstreamer-1.0"
export GST_PLUGIN_SCANNER="$HERE/usr/lib/x86_64-linux-gnu/gstreamer1.0/gstreamer-1.0/gst-plugin-scanner"
export GST_REGISTRY="${XDG_CACHE_HOME:-$HOME/.cache}/gstreamer-1.0/registry-vokoscreenNG-appimage-$(uname -m).bin"

exec "$HERE/usr/bin/vokoscreenNG" "$@"
APPRUN
chmod +x "$APPDIR/AppRun"

###############################################################################
# Pack the AppImage
###############################################################################
say "Packing the AppImage"
rm -f "$OUTPUT"
ARCH=x86_64 VERSION="3.1.0" APPIMAGE_EXTRACT_AND_RUN=1 \
    "$APPIMAGETOOL" --appimage-extract-and-run --no-appstream \
    "$APPDIR" "$OUTPUT" 2>&1 | tee "$LOG_DIR/appimage.log"

[ -f "$OUTPUT" ] || die "appimagetool did not create $OUTPUT"
chmod +x "$OUTPUT"
rm -rf "$WORK_DIR"

say "Done"
ls -lh "$OUTPUT"
