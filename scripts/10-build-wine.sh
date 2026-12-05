#!/usr/bin/env bash
# Step 1: build a private copy of Fedora's Wine with the fixes Avid needs.
#
#  - downloads Fedora's own Wine source package for the *installed* version
#    (upstream tarball + Fedora's CJK patch + the full Wine Staging set)
#  - applies patches/wine/*.patch (kernel32, powrprof, mpr, winmm, winex11, netapi32, advapi32)
#  - builds only the changed files: six DLLs with mingw, and the X11 driver (winex11.so)
#  - copies Fedora's Wine install to $WINE_AVID_ROOT and swaps the changed files in
#
# The system Wine is never modified. Fedora updates will not touch the copy,
# which is intended: rerun this script after a Wine update if you want it.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need rpm dnf rpm2cpio cpio x86_64-w64-mingw32-gcc gcc make flex bison perl python3 curl

ver=$(rpm -q --qf '%{VERSION}-%{RELEASE}' wine-core) || die "Fedora's wine-core is not installed"
upver=${ver%%-*}
say "installed Wine: $ver"

src="$AVID_WORK_DIR/wine-src"; bld="$AVID_WORK_DIR/wine-build64"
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
(cd "$src" && rpm2cpio wine-"$ver".src.rpm | cpio -idm --quiet 2>/dev/null)

# 2. Recreate Fedora's source tree: upstream + cjk patch + Wine Staging.
tree="$src/wine-$upver"
if [ ! -f "$tree/.avid-prepared" ]; then
  say "preparing source tree (upstream + Fedora patch + Wine Staging)"
  rm -rf "$tree"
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
  touch "$tree/.avid-prepared"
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
    || die "configure did not find lib$lib development files (run scripts/00-install-deps.sh, then delete $bld)"
done
DLLS=(dlls/kernel32/x86_64-windows/kernel32.dll dlls/powrprof/x86_64-windows/powrprof.dll
      dlls/mpr/x86_64-windows/mpr.dll dlls/winmm/x86_64-windows/winmm.dll
      dlls/netapi32/x86_64-windows/netapi32.dll dlls/advapi32/x86_64-windows/advapi32.dll)
UNIXLIBS=(dlls/winex11.drv/winex11.so)
say "building ${#DLLS[@]} DLLs and the X11 driver"
(cd "$bld" && make -j"$(nproc)" "${DLLS[@]}" "${UNIXLIBS[@]}" > "$AVID_WORK_DIR/make.log" 2>&1) \
  || die "build failed, see $AVID_WORK_DIR/make.log"

# 5. Private Wine: a copy of Fedora's layout (Wine finds its files relative to itself).
say "creating private Wine in $WINE_AVID_ROOT"
rm -rf "$WINE_AVID_ROOT"
mkdir -p "$WINE_AVID_ROOT/bin" "$WINE_AVID_ROOT/lib64" "$WINE_AVID_ROOT/share"
cp -a --reflink=auto /usr/lib64/wine-wow64 "$WINE_AVID_ROOT/lib64/"
cp -a --reflink=auto /usr/share/wine "$WINE_AVID_ROOT/share/"
cp -a /usr/bin/wine64 /usr/bin/wineserver64 "$WINE_AVID_ROOT/bin/"
ln -sf wine64 "$WINE_AVID_ROOT/bin/wine"
ln -sf wineserver64 "$WINE_AVID_ROOT/bin/wineserver"
for d in "${DLLS[@]}"; do
  n=$(basename "$d")
  cp "$WINE_PE_DIR/$n" "$WINE_PE_DIR/$n.fedora"
  cp "$bld/$d" "$WINE_PE_DIR/$n"
done
for d in "${UNIXLIBS[@]}"; do
  n=$(basename "$d")
  cp "$WINE_UNIX_DIR/$n" "$WINE_UNIX_DIR/$n.fedora"
  cp "$bld/$d" "$WINE_UNIX_DIR/$n"
done
"$WINE_BIN" --version >/dev/null || die "private Wine does not start"
ok "private Wine ready: $("$WINE_BIN" --version) with patched kernel32, powrprof, mpr, winmm, netapi32, advapi32, winex11"
