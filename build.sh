#!/bin/bash
#
# build.sh - build vokoscreenNG 3.1.0 with the project patches applied and
#            create an installable Debian package in ./build
#
# Usage:
#   ./build.sh [--sysroot DIR] [--no-clean] [--help]
#
# The pristine source is downloaded from the Ubuntu archive (source package
# vokoscreen-ng 3.1.0-1) when ./vokoscreenNG-3.1.0 is missing and kept
# unmodified; the patches in ./patches are applied to a temporary copy under
# ./build/work which is removed after the build.  The package is written to
# ./build/.  ./info.txt describes the patches, the package and the
# installation.
#
# Requirements (Ubuntu / Debian):
#   sudo apt install build-essential qtbase5-dev qtbase5-dev-tools \
#                    qtmultimedia5-dev qttools5-dev-tools \
#                    libqt5x11extras5-dev libgstreamer1.0-dev libpulse-dev \
#                    libwayland-dev
#
# If the -dev packages cannot be installed on the build host, the build can
# use development headers extracted from the distribution packages instead:
#   ./build.sh --sysroot /path/to/sysroot
# (the sysroot must contain usr/include, usr/lib/<multiarch>/pkgconfig, ...)

set -u

ROOT="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
UPSTREAM_VERSION="3.1.0"
SRC="$ROOT/vokoscreenNG-$UPSTREAM_VERSION"
WORK_ROOT="$ROOT/build/work"
WORK_SRC="$WORK_ROOT/vokoscreenNG-$UPSTREAM_VERSION"
SRC_SRC="$WORK_SRC/src"
SOURCE_TAR="$ROOT/vokoscreen-ng_${UPSTREAM_VERSION}.orig.tar.gz"
SOURCE_URL="https://archive.ubuntu.com/ubuntu/pool/universe/v/vokoscreen-ng/vokoscreen-ng_${UPSTREAM_VERSION}.orig.tar.gz"
SOURCE_SHA256="58ed792732b2129bec88b142f9b3a82c76a88c70d5f8b32b8332bdd6d8d5cbe4"
PATCH_DIR="$ROOT/patches"
DEBIAN="$ROOT/debian"
BUILD="$ROOT/build"
PKGROOT="$BUILD/pkgroot"
PKG="vokoscreen-ng"
MAINTAINER="Mahmoud <mahmoud@localhost>"
HOMEPAGE="https://linuxecke.volkoh.de/vokoscreen/vokoscreen.html"

SYSROOT="${VOKO_SYSROOT:-}"
DO_CLEAN=yes

log()  { printf '%s\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

download() {
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 3 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$2" "$1"
    else
        fail "curl or wget not found (needed to download the source code)"
    fi
}

usage() {
    sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        --sysroot)  [ $# -ge 2 ] || fail "--sysroot needs a directory"
                    SYSROOT="$2"; shift 2 ;;
        --no-clean) DO_CLEAN=no; shift ;;
        -h|--help)  usage; exit 0 ;;
        *)          fail "unknown option: $1 (try --help)" ;;
    esac
done

#
# Source code (kept pristine and separate from the patches)
#
if [ ! -f "$SRC/src/vokoscreenNG.pro" ]; then
    log "==> Downloading vokoscreenNG $UPSTREAM_VERSION source from the Ubuntu archive"
    rm -rf "$SRC"
    rm -f "$SOURCE_TAR" "$SOURCE_TAR.part"
    download "$SOURCE_URL" "$SOURCE_TAR.part" \
        || fail "cannot download $SOURCE_URL"
    echo "$SOURCE_SHA256  $SOURCE_TAR.part" | sha256sum -c - >/dev/null 2>&1 \
        || fail "checksum mismatch for $( basename "$SOURCE_TAR" )"
    mv -f "$SOURCE_TAR.part" "$SOURCE_TAR"
    tar -xzf "$SOURCE_TAR" -C "$ROOT" \
        || fail "cannot extract $( basename "$SOURCE_TAR" )"
    rm -f "$SOURCE_TAR"
fi

#
# Sanity checks
#
[ -f "$SRC/src/vokoscreenNG.pro" ] || fail "$SRC/src/vokoscreenNG.pro not found (restore the source tree in ./vokoscreenNG-3.1.0, see info.txt)"
[ -f "$DEBIAN/changelog" ]         || fail "$DEBIAN/changelog not found"
command -v qmake      >/dev/null 2>&1 || fail "qmake not found (install qtbase5-dev-tools / qttools5-dev-tools)"
command -v make       >/dev/null 2>&1 || fail "make not found (install build-essential)"
command -v dpkg-deb   >/dev/null 2>&1 || fail "dpkg-deb not found"

MULTIARCH="$( dpkg-architecture -qDEB_HOST_MULTIARCH 2>/dev/null || echo x86_64-linux-gnu )"
ARCH="$( dpkg-architecture -qDEB_HOST_ARCH 2>/dev/null || echo amd64 )"
JOBS="$( nproc 2>/dev/null || echo 2 )"
VERSION="$( cd "$ROOT" && dpkg-parsechangelog -SVersion 2>/dev/null )"
[ -n "$VERSION" ] || VERSION="$( sed -n '1s/^[^(]*(\([^)]*\)).*$/\1/p' "$DEBIAN/changelog" )"
[ -n "$VERSION" ] || fail "cannot read version from debian/changelog"

# If the -dev packages are not installed, an already extracted sysroot can be
# used. It may be given with --sysroot / VOKO_SYSROOT, or live in .sysroot.
if [ -z "$SYSROOT" ] && [ -d "$ROOT/.sysroot" ]; then
    SYSROOT="$ROOT/.sysroot"
    log "Note: using development sysroot $SYSROOT"
fi
if [ -z "$SYSROOT" ]; then
    # Known sysroot used when this package was built without root access.
    if [ -d /tmp/opencode/debs/sysroot ]; then
        SYSROOT=/tmp/opencode/debs/sysroot
        log "Note: using development sysroot $SYSROOT"
    fi
fi

QMAKE_ARGS=()
if [ -n "$SYSROOT" ]; then
    [ -d "$SYSROOT/usr/include" ] || fail "invalid sysroot: $SYSROOT"
    QTINC="$SYSROOT/usr/include/$MULTIARCH/qt5"
    export PKG_CONFIG_PATH="$SYSROOT/usr/lib/$MULTIARCH/pkgconfig:$SYSROOT/usr/share/pkgconfig:/usr/lib/$MULTIARCH/pkgconfig:/usr/share/pkgconfig"
    export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
    export QMAKEMODULES="$SYSROOT/usr/lib/$MULTIARCH/qt5/mkspecs/modules"

    QMAKE_ARGS+=(
        "INCLUDEPATH+=$SYSROOT/usr/include"
        "INCLUDEPATH+=$QTINC"
        "QMAKE_LIBDIR+=$SYSROOT/usr/lib/$MULTIARCH"
    )
    for module in QtMultimedia QtX11Extras; do
        [ -d "$QTINC/$module" ] || continue
        QMAKE_ARGS+=( "INCLUDEPATH+=$QTINC/$module" )
        qversion="$( cd "$QTINC/$module" && ls -d [0-9]* 2>/dev/null | head -n 1 )"
        [ -n "$qversion" ] && QMAKE_ARGS+=( "INCLUDEPATH+=$QTINC/$module/$qversion" )
    done
fi

# Find a working lrelease (the qtchooser wrapper alone does not work).
find_lrelease() {
    local candidate
    for candidate in \
        "${SYSROOT:+$SYSROOT/usr/lib/qt5/bin/lrelease}" \
        "/usr/lib/qt5/bin/lrelease" \
        "$( command -v lrelease 2>/dev/null )" \
        "$( command -v lrelease-qt5 2>/dev/null )"
    do
        [ -n "$candidate" ] && [ -x "$candidate" ] || continue
        if "$candidate" -version >/dev/null 2>&1; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

LRELEASE="$( find_lrelease )" || fail "no working lrelease found (install qttools5-dev-tools)"
QMAKE_ARGS+=( "QMAKE_LRELEASE=$LRELEASE" )

#
# Prepare a patched copy of the pristine source tree
#
log "==> Preparing patched source tree"
rm -rf "$WORK_ROOT"
mkdir -p "$WORK_ROOT"
cp -a "$SRC" "$WORK_SRC" || fail "cannot copy the source tree"
rm -f "$WORK_SRC/Makefile" "$WORK_SRC/.qmake.stash"

shopt -s nullglob
PATCHES=( "$PATCH_DIR"/*.patch )
shopt -u nullglob
[ ${#PATCHES[@]} -gt 0 ] || fail "no patches found in $PATCH_DIR"

for p in "${PATCHES[@]}"; do
    log "    $( basename "$p" )"
    ( cd "$WORK_SRC" && patch -p1 --forward --batch < "$p" >/dev/null ) \
        || fail "cannot apply $( basename "$p" )"
done

#
# Build
#
log "==> Building vokoscreenNG $VERSION ($ARCH)"
cd "$SRC_SRC" || fail "cannot enter $SRC_SRC"

if [ "$DO_CLEAN" = yes ] && [ -f Makefile ]; then
    make clean >/dev/null 2>&1 || true
fi
rm -f Makefile .qmake.stash

qmake "${QMAKE_ARGS[@]}" vokoscreenNG.pro || fail "qmake failed (missing development packages? see the header of this script for the apt command, or use --sysroot DIR)"

# The Qt module files of a sysroot point to absolute library paths in /usr.
# Replace them with -l flags; the libraries are found via QMAKE_LIBDIR.
if [ -n "$SYSROOT" ]; then
    sed -i \
        -e "s#/usr/lib/$MULTIARCH/libQt5X11Extras.so#-lQt5X11Extras#g" \
        -e "s#/usr/lib/$MULTIARCH/libQt5Multimedia.so#-lQt5Multimedia#g" \
        Makefile
fi

make -j"$JOBS" || fail "make failed"
[ -x "$SRC_SRC/vokoscreenNG" ] || fail "binary was not created"

#
# Stage the package
#
log "==> Staging package"
rm -rf "$PKGROOT"
mkdir -p "$PKGROOT/DEBIAN"
chmod 755 "$PKGROOT"

install -Dm755 "$SRC_SRC/vokoscreenNG"                        "$PKGROOT/usr/bin/vokoscreenNG"
install -Dm644 "$SRC_SRC/applications/vokoscreenNG.desktop"   "$PKGROOT/usr/share/applications/vokoscreenNG.desktop"
install -Dm644 "$SRC_SRC/applications/vokoscreenNG.png"       "$PKGROOT/usr/share/icons/hicolor/256x256/apps/vokoscreenNG.png"
install -Dm644 "$DEBIAN/manpage/vokoscreenNG.1"           "$PKGROOT/usr/share/man/man1/vokoscreenNG.1"
install -Dm644 "$DEBIAN/upstream/de.volkoh.linuxecke.vokoscreen_ng.metainfo.xml" \
                                                              "$PKGROOT/usr/share/metainfo/de.volkoh.linuxecke.vokoscreen_ng.metainfo.xml"

install -Dm644 "$DEBIAN/copyright"                        "$PKGROOT/usr/share/doc/$PKG/copyright"
install -Dm644 "$WORK_SRC/README.md"                          "$PKGROOT/usr/share/doc/$PKG/README.md"
install -Dm644 "$DEBIAN/changelog"                        "$PKGROOT/usr/share/doc/$PKG/changelog.Debian"
install -Dm644 "$DEBIAN/README.Debian"                    "$PKGROOT/usr/share/doc/$PKG/README.Debian"
install -Dm644 "$WORK_SRC/place-to-keep/features-in-version-4.txt" "$PKGROOT/usr/share/doc/$PKG/features-in-version-4.txt"
install -Dm644 "$DEBIAN/lintian-overrides"                "$PKGROOT/usr/share/lintian/overrides/$PKG"

gzip -9n "$PKGROOT/usr/share/man/man1/vokoscreenNG.1"
gzip -9n "$PKGROOT/usr/share/doc/$PKG/README.md"
gzip -9n "$PKGROOT/usr/share/doc/$PKG/changelog.Debian"

DEPENDS="$( cd "$ROOT" && dpkg-shlibdeps -O "$SRC_SRC/vokoscreenNG" 2>/dev/null | sed -n 's/^shlibs:Depends=//p' )"
[ -n "$DEPENDS" ] || DEPENDS="libc6 (>= 2.34), libgcc-s1 (>= 3.0), libglib2.0-0 (>= 2.12.0), libgstreamer1.0-0 (>= 1.0.0), libpulse0 (>= 0.99.1), libqt5core5a (>= 5.15.1), libqt5dbus5 (>= 5.0.2), libqt5gui5 (>= 5.11.0~rc1) | libqt5gui5-gles (>= 5.11.0~rc1), libqt5multimedia5 (>= 5.14.1), libqt5network5 (>= 5.14.1), libqt5widgets5 (>= 5.15.1), libqt5x11extras5 (>= 5.7.0), libstdc++6 (>= 4.1.1), libwayland-client0 (>= 1.0.2), libx11-6"

INSTALLED_SIZE="$( du -sk --exclude=DEBIAN "$PKGROOT" | cut -f1 )"

cat > "$PKGROOT/DEBIAN/control" <<EOF
Package: $PKG
Version: $VERSION
Architecture: $ARCH
Maintainer: $MAINTAINER
Installed-Size: $INSTALLED_SIZE
Depends: $DEPENDS, gstreamer1.0-plugins-good
Recommends: gstreamer1.0-libav, gstreamer1.0-pulseaudio, libqt5multimedia5-plugins, pulseaudio
Suggests: gstreamer1.0-plugins-ugly, gstreamer1.0-plugins-bad, gstreamer1.0-vaapi, intel-media-va-driver
Provides: vokoscreen
Replaces: vokoscreen (<< 2.5.0-6~)
Breaks: vokoscreen (<< 2.5.0-6~)
Section: video
Priority: optional
Homepage: $HOMEPAGE
Description: easy to use screencast creator
 vokoscreenNG can be used to record videos from computers screen, webcams,
 external cameras, etc. This graphical tool can produce educational videos,
 live recordings of browser navigation, tutorials of installations, record
 videoconferences, etc. You can capture an alone video or video and sound.
 .
 This program can save files in some formats and use some codecs for video
 and audio:
 .
   - Video: x264, openh264, H.264 (Intel GPU), MPEG-2 (Intel GPU) and VP8.
   - Audio: vorbis, flac, opus, mp3 and aac.
   - File : mkv, webm, avi, mp4 and mov.
 .
 vokoscreenNG is a modern full replacement for vokoscreen, both written by
 Volker Kohaupt. The main difference is that vokoscreen uses ffmpeg as base,
 while vokoscreenNG has been rewritten from scratch and is based in GStreamer.
 .
 This local build shows "vokoscreenNG (with fixes) 3.1.0" in the title
 bar and adds an optional "Recording Finished" on-screen message which is
 shown after a recording has been stopped. Its duration can be set with a
 slider below the "Countdown" option (0 seconds disables it).
EOF

#
# Build the .deb
#
log "==> Creating package"
mkdir -p "$BUILD"
rm -f "$BUILD"/*.deb
DEB="$BUILD/${PKG}_${VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$PKGROOT" "$DEB" >/dev/null || fail "dpkg-deb failed"
rm -rf "$PKGROOT"

#
# Keep only packages that actually need to be (re)installed.
#
INSTALLED_VERSION="$( dpkg-query -W -f='${Version}' "$PKG" 2>/dev/null || true )"
NEEDS_INSTALL=yes
if [ -n "$INSTALLED_VERSION" ] && dpkg --compare-versions "$INSTALLED_VERSION" gt "$VERSION"; then
    NEEDS_INSTALL=no
    rm -f "$DEB"
    log "Note: $PKG $INSTALLED_VERSION is newer than $VERSION, the package is not needed and was removed."
fi

#
# info.txt
#
mkdir -p "$BUILD"
if [ "$NEEDS_INSTALL" = yes ]; then
    DEB_NAME="$( basename "$DEB" )"
    DEB_SIZE="$( du -h "$DEB" | cut -f1 )"
    if [ "$INSTALLED_VERSION" = "$VERSION" ]; then
        INSTALL_STATE="same version as the installed distribution build - reinstall to replace it"
    else
        INSTALL_STATE="not installed yet - this package should be installed"
    fi
else
    INSTALL_STATE="installed version $INSTALLED_VERSION is newer - nothing to reinstall"
    DEB_NAME="(none - the installed version is newer)"
    DEB_SIZE="-"
fi

if [ -n "$SYSROOT" ]; then
    BUILD_NOTE="The package was compiled against development headers extracted
from the official distribution packages (qmake sysroot: $SYSROOT),
because the -dev packages could not be installed on this build host.
The binary links against the normal system libraries; it contains no
RPATH/RUNPATH and no bundled libraries."
else
    BUILD_NOTE="The package was compiled from source against the system
development packages."
fi

cat > "$ROOT/info.txt" <<EOF
vokoscreenNG $VERSION - local build
==================================

Overview
--------
  Local build of vokoscreenNG 3.1.0 (the version of the installed
  distribution package $PKG $VERSION) with three patches applied:

    001  "Recording Finished" on-screen message after stopping a recording
    002  countdown flicker fix
    003  "(with fixes)" in the title bar

  The package keeps the name and version of the distribution package, so
  it replaces the installed distribution build of the same version.

Contents of this folder
-----------------------
  build/             the installable Debian package and AppImage (only
                     packages that need to be (re)installed are kept here)
  vokoscreenNG-3.1.0/ pristine vokoscreenNG 3.1.0 source from the Ubuntu
                     22.04 source package (vokoscreen-ng 3.1.0-1); the
                     patches are applied to a temporary copy by build.sh
  patches/           the source patches as a numbered series (see below)
  debian/            Debian packaging used by build.sh
  build.sh           build and packaging script
  build-appimage.sh  portable AppImage builder
  info.txt           this file

Package
-------
  File:          $DEB_NAME
  Package name:  $PKG
  Version:       $VERSION
  Architecture:  $ARCH
  Package size:  $DEB_SIZE
  Status:        $INSTALL_STATE
  Built:         $( date '+%Y-%m-%d %H:%M:%S' )

Patches
-------
  The patches are a numbered series and apply in ascending order to the
  pristine vokoscreenNG 3.1.0 source. Each patch builds on the previous
  one.

  001-recording-finished-osd.patch
      Adds the option "Recording Finished" directly below "Countdown" in
      the Screencast tab, with a slider for the display duration
      (0 - 5 seconds, 0 = off). After a screen recording is stopped, the
      message "Recording Finished" is shown in the middle of the screen;
      it does not block mouse or keyboard input. The value is stored with
      all other settings. The maximum of the Countdown slider is set to
      5 seconds as well, and the new text is added to all translations.

      Changed files:
        src/countdown/QvkCountdown.{h,cpp}
        src/countdown/QvkCountdownWindow.{h,cpp}
        src/mainwindow.{h,cpp}
        src/formMainWindow.ui
        src/language/*.ts, src/vokoscreen-version-3.ts

  002-countdown-flicker.patch
      Fixes the countdown that sometimes flickered into the first frames
      of a recording:
        - the countdown window opacity is set to 0 before it is hidden, so
          the fade-out animation of the window manager/compositor is not
          visible on the screen any more
        - the recording start is delayed by 300 ms after the countdown
          window is hidden, so the window is really gone and the screen is
          repainted before the capture starts
        - a still visible "Recording Finished" message is hidden when a
          new recording is started, and a pending countdown finish is
          cancelled when a countdown is aborted

      Changed files:
        src/countdown/QvkCountdown.{h,cpp}
        src/countdown/QvkCountdownWindow.{h,cpp}
        src/mainwindow.cpp

      Background: the problem is not reported in the vokoscreenNG issue
      tracker, and the upstream code still hides the countdown window and
      starts the recording in the same event loop turn. With an active
      compositor a hidden window is faded out (about 250 ms in KWin), and
      that fading window was captured when the recording started.

  003-titlebar-with-fixes.patch
      Adds "(with fixes)" after the application name in the window title:
      the title bar shows "vokoscreenNG (with fixes) 3.1.0" instead of
      "vokoscreenNG 3.1.0". Both the X11 and the Wayland main windows are
      updated.

      Changed files:
        src/mainwindow.cpp
        src/wayland/mainWindow_wl.cpp

  See patches/README.md for the patch numbering.

Installation
------------
  sudo apt install --reinstall ./build/$DEB_NAME

  or:
  sudo dpkg -i build/$DEB_NAME
  sudo apt -f install

  Reinstalling is required because the package has the same version as
  the installed distribution build but different content.

Uninstall / go back to the distribution package
-----------------------------------------------
  sudo apt remove $PKG
  sudo apt install --reinstall $PKG            # distribution version
  sudo apt install --reinstall $PKG=$VERSION   # exact distribution version

Rebuild
-------
  build.sh uses the pristine source tree in ./vokoscreenNG-3.1.0
  (downloading vokoscreen-ng_3.1.0.orig.tar.gz from the Ubuntu archive when
  it is missing), copies it to build/work and applies every patch in
  ./patches in ascending order to that copy:

    ./build.sh

    ./build.sh --sysroot DIR   # use extracted development headers
    ./build.sh --help

  The AppImage is built from the Debian package with:

    ./build-appimage.sh

  $BUILD_NOTE

  Only packages whose version is newer than the installed one are removed
  from the build directory; a package with the same version is kept,
  because it replaces the distribution build.

EOF
rm -rf "$WORK_ROOT"

log ""
log "==> Done"
if [ "$NEEDS_INSTALL" = yes ]; then
    log "    Package: $DEB"
    log "    Install: sudo apt install --reinstall ./build/$( basename "$DEB" )"
else
    log "    No package needed, $PKG $INSTALLED_VERSION is already installed."
fi
log "    Info:    $ROOT/info.txt"
