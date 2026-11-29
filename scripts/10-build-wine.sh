#!/usr/bin/env bash
# Step 1: build a private copy of Fedora's Wine with three fixes Avid needs.
#
#  - downloads Fedora's own Wine source package for the *installed* version
#    (upstream tarball + Fedora's CJK patch + the full Wine Staging set)
#  - applies patches/wine/*.patch (kernel32, powrprof, mpr)
#  - builds only the three changed DLLs with mingw
#  - copies Fedora's Wine install to $WINE_AVID_ROOT and swaps the three DLLs in
#
# The system Wine is never modified. Fedora updates will not touch the copy,
# which is intended: rerun this script after a Wine update if you want it.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need rpm dnf rpm2cpio cpio x86_64-w64-mingw32-gcc gcc make flex bison perl python3

ver=$(rpm -q --qf '%{VERSION}-%{RELEASE}' wine-core) || die "Fedora's wine-core is not installed"
upver=${ver%%-*}
say "installed Wine: $ver"

src="$AVID_WORK_DIR/wine-src"; bld="$AVID_WORK_DIR/wine-build64"
mkdir -p "$src"

# 1. Fedora's source package (no sudo needed).
if ! ls "$src"/wine-"$ver".src.rpm >/dev/null 2>&1; then
  say "downloading Fedora source package wine-$ver"
  (cd "$src" && dnf download --source --enablerepo=fedora-source,updates-source "wine-$ver")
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

# 4. Minimal 64-bit configure; we only need the PE side of three DLLs.
mkdir -p "$bld"
if [ ! -f "$bld/Makefile" ]; then
  say "configuring (64-bit, minimal)"
  (cd "$bld" && "$tree/configure" --enable-win64 --enable-archs=x86_64 --disable-tests \
     --without-x --without-freetype --without-wayland --without-gstreamer --without-vulkan \
     --without-opengl --without-pulse --without-alsa --without-cups --without-sane \
     --without-gphoto --without-v4l2 --without-pcap --without-usb --without-krb5 \
     --without-gssapi --without-netapi --without-dbus --without-oss --without-capi \
     --without-sdl --without-udev --without-unwind --without-ffmpeg > "$AVID_WORK_DIR/configure.log" 2>&1) \
    || die "configure failed, see $AVID_WORK_DIR/configure.log"
fi
DLLS=(dlls/kernel32/x86_64-windows/kernel32.dll dlls/powrprof/x86_64-windows/powrprof.dll dlls/mpr/x86_64-windows/mpr.dll)
say "building ${#DLLS[@]} DLLs"
(cd "$bld" && make -j"$(nproc)" "${DLLS[@]}" > "$AVID_WORK_DIR/make.log" 2>&1) \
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
"$WINE_BIN" --version >/dev/null || die "private Wine does not start"
ok "private Wine ready: $("$WINE_BIN" --version) with patched kernel32, powrprof, mpr"
