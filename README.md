# vokoscreenNG 3.1.0 with fixes

This repository contains the pristine source code of vokoscreenNG 3.1.0
from the Ubuntu 22.04 source package `vokoscreen-ng 3.1.0-1`, a set of
patches that add fixes and features on top of it, and scripts that build
Debian and portable AppImage packages from those sources.

The upstream `vokoscreen-ng_3.1.0.orig.tar.gz` is identical to the upstream
GitHub tag `3.1.0`. The source code is in `vokoscreenNG-3.1.0/`, and the
Debian packaging from the distribution source package is in `debian/`. The
patches of this project are kept separately in `patches/` and are applied
to a temporary copy during the build, so they stay independent of the
source code. If `vokoscreenNG-3.1.0/` is missing, `build.sh` downloads the
orig tarball from the Ubuntu archive.

## Downloads

The packages built from these patches are published in the
[Releases](../../releases) page:

* `vokoscreen-ng_3.1.0-1_amd64.deb` – the patched vokoscreen-ng package.
* `vokoscreenNG-3.1.0-fixes-x86_64.AppImage` – a portable AppImage.

The `.deb` package keeps the same name and version as the original Ubuntu
package.

## Patches

| # | Patch | Description |
|---|-------|-------------|
| 1 | `001-recording-finished-osd.patch` | "Recording Finished" on-screen message after stopping a recording |
| 2 | `002-countdown-flicker.patch` | Fix countdown flickering into the first recorded frames |
| 3 | `003-titlebar-with-fixes.patch` | "(with fixes)" after the application name in the title bar |

`info.txt` documents every patch in detail.

## Building

Requirements: an Ubuntu 22.04 system (or a compatible Debian system) with
the Qt5/GStreamer development packages (`qtbase5-dev`,
`qtbase5-dev-tools`, `qtmultimedia5-dev`, `qttools5-dev-tools`,
`libqt5x11extras5-dev`, `libgstreamer1.0-dev`, `libpulse-dev`,
`libwayland-dev`), `make`, `patch`, `dpkg-deb`, `curl` or `wget`.

### Debian package

```sh
./build.sh
```

The script uses the pristine source in `vokoscreenNG-3.1.0/` (downloading
the Ubuntu orig tarball when it is missing), copies it to `build/work`,
applies every patch from `patches/` in ascending order and builds
`build/vokoscreen-ng_3.1.0-1_amd64.deb`.

### AppImage

```sh
./build-appimage.sh
```

The script unpacks the Debian package into an AppDir, bundles the Qt and
GStreamer libraries and plugins, and packs
`build/vokoscreenNG-3.1.0-fixes-x86_64.AppImage` with `appimagetool`.

## License

vokoscreenNG is free software, distributed under the GNU General Public
License version 2 or later. The patches in this repository follow the same
license.
