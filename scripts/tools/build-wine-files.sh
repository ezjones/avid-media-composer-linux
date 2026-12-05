#!/usr/bin/env bash
# Build the 7 files of Fedora's Wine that patches/wine/ changes, for the installed
# Fedora Wine, and put them in OUTDIR:
#
#   OUTDIR/VERSION                     Fedora's wine-core version-release they match
#   OUTDIR/x86_64-windows/<name>.dll   kernel32, powrprof, mpr, winmm, netapi32, advapi32
#   OUTDIR/x86_64-unix/winex11.so      the X11 driver
#
# Usage: build-wine-files.sh OUTDIR
#
# Used by the CI workflow that publishes them (.github/workflows/wine-files.yml),
# and by step 10 when no prebuilt set exists for the installed Wine.
#
#  - downloads Fedora's own Wine source package for the *installed* version
#    (upstream tarball + Fedora's CJK patch + the full Wine Staging set)
#  - applies patches/wine/*.patch
#  - builds only the changed files: six DLLs with mingw, and the X11 driver
#
# Needs the BUILD_PKGS from lib.sh. Nothing is installed; no sudo.
set -euo pipefail
source "$(dirname "$0")/../lib.sh"
for t in rpm dnf rpm2cpio cpio patch x86_64-w64-mingw32-gcc gcc make flex bison perl python3 curl; do
  command -v "$t" >/dev/null || die "missing tool: $t (install BUILD_PKGS from scripts/lib.sh)"
done

out=${1:-}; [ -n "$out" ] || die "usage: $0 OUTDIR"
ver=$(fedora_wine_version) || die "Fedora's wine-core is not installed"
upver=${ver%%-*}
say "building the patched files for Fedora's Wine $ver"

mkdir -p "$AVID_WORK_DIR"
src="$AVID_WORK_DIR/wine-src"; bld="$AVID_WORK_DIR/wine-build64-$ver"
mkdir -p "$src"

# 1. Fedora's source package (no sudo needed).
if ! ls "$src"/wine-"$ver".src.rpm >/dev/null 2>&1; then
  say "downloading Fedora source package wine-$ver"
  # Fedora's repositories only carry the newest build. When the installed Wine is older than
  # that, its source package is still in Fedora's build system (Koji).
  rel=${ver#*-}
  (cd "$src" && dnf download -y --source --enablerepo=fedora-source,updates-source "wine-$ver" >/dev/null 2>&1) \
    || { say "not in the repositories any more, fetching it from Fedora's build system (Koji)"
         curl -fsSL -o "$src/wine-$ver.src.rpm.part" \
           "https://kojipkgs.fedoraproject.org/packages/wine/$upver/$rel/src/wine-$ver.src.rpm" \
           && mv "$src/wine-$ver.src.rpm.part" "$src/wine-$ver.src.rpm"; } \
    || die "could not download wine-$ver.src.rpm (or run 'sudo dnf upgrade wine\*' and try again)"
fi
(cd "$src" && rpm2cpio wine-"$ver".src.rpm | cpio -idmu --quiet 2>/dev/null)

# 2. Recreate Fedora's source tree: upstream + cjk patch + Wine Staging.
#    The marker holds the version and a hash of our patches, so a new Wine or a
#    changed patch prepares the tree again.
tree="$src/wine-$upver"
stamp="$ver $(cat "$REPO_DIR"/patches/wine/*.patch | sha256sum | cut -d' ' -f1)"
if [ "$(cat "$tree/.avid-prepared" 2>/dev/null)" != "$stamp" ]; then
  say "preparing source tree (upstream + Fedora patch + Wine Staging)"
  rm -rf "$tree" "$bld"
  (cd "$src" && tar -xf "wine-$upver.tar.xz")
  [ -f "$src/wine-cjk.patch" ] && patch -d "$tree" -p1 -s < "$src/wine-cjk.patch"
  if [ -f "$src/wine-staging-$upver.tar.gz" ]; then
    gzip -dc "$src/wine-staging-$upver.tar.gz" | tar -xf - -C "$tree" --strip-components=1
    # --no-autoconf: autoreconf is only needed for DLLs Staging *adds*; we build none of those.
    (cd "$tree" && python3 staging/patchinstall.py DESTDIR="$tree" --all --no-autoconf > "$AVID_WORK_DIR/staging.log" 2>&1) \
      || die "Wine Staging patches failed, see $AVID_WORK_DIR/staging.log"
    (cd "$tree" && ./tools/make_requests >/dev/null)
  fi
  # 3. Our fixes.
  for p in "$REPO_DIR"/patches/wine/*.patch; do
    say "applying $(basename "$p")"
    patch -d "$tree" -p1 -s < "$p" || die "patch failed: $p (Wine version $upver may need the patch refreshed)"
  done
  echo "$stamp" > "$tree/.avid-prepared"
fi

# 4. Minimal 64-bit configure: the PE side of six DLLs, plus the X11 driver. X, OpenGL and
#    Vulkan stay enabled so that the rebuilt driver has the same features as Fedora's.
mkdir -p "$bld"
if [ ! -f "$bld/Makefile" ]; then
  say "configuring (64-bit, minimal)"
  (cd "$bld" && "$tree/configure" --enable-win64 --enable-archs=x86_64 --disable-tests \
     --with-x --with-opengl --with-vulkan --without-freetype --without-wayland --without-gstreamer \
     --without-pulse --without-alsa --without-cups --without-sane \
     --without-gphoto --without-v4l2 --without-pcap --without-usb --without-krb5 \
     --without-gssapi --without-netapi --without-dbus --without-oss --without-capi \
     --without-sdl --without-udev --without-unwind --without-ffmpeg > "$AVID_WORK_DIR/configure.log" 2>&1) \
    || die "configure failed, see $AVID_WORK_DIR/configure.log"
fi
# A missing header would silently drop a feature (keyboard layouts, cursors, gamma, ...) from the driver.
for lib in X11 XEXT XCOMPOSITE XCURSOR XFIXES XI XINERAMA XKBREGISTRY XRANDR XRENDER XXF86VM GL VULKAN; do
  grep -q "^#define SONAME_LIB$lib " "$bld/include/config.h" \
    || die "configure did not find lib$lib development files (install BUILD_PKGS from scripts/lib.sh, then delete $bld)"
done
say "building ${#WINE_PATCHED_DLLS[@]} DLLs and the X11 driver"
(cd "$bld" && make -j"$(nproc)" "${WINE_PATCHED_DLLS[@]}" "${WINE_PATCHED_UNIXLIBS[@]}" > "$AVID_WORK_DIR/make.log" 2>&1) \
  || die "build failed, see $AVID_WORK_DIR/make.log"

# 5. Output.
rm -rf "$out"; mkdir -p "$out/x86_64-windows" "$out/x86_64-unix"
for d in "${WINE_PATCHED_DLLS[@]}"; do cp "$bld/$d" "$out/x86_64-windows/"; done
for d in "${WINE_PATCHED_UNIXLIBS[@]}"; do cp "$bld/$d" "$out/x86_64-unix/"; done
echo "$ver" > "$out/VERSION"
ok "patched files for Wine $ver in $out"
