#!/usr/bin/env bash
# Step 1: a private copy of Fedora's Wine with the fixes Avid needs.
#
# The fixes (patches/wine/*.patch) change 7 files of Wine: six DLLs (kernel32,
# powrprof, mpr, winmm, netapi32, advapi32) and the X11 driver (winex11.so).
#
#  - gets those 7 files for the installed Fedora Wine: downloaded ready-made
#    from this project's GitHub Releases (built from patches/wine/ by
#    .github/workflows/wine-files.yml), or, when there is no release for this
#    exact Wine version or AVID_BUILD_WINE=1, built here with
#    scripts/tools/build-wine-files.sh (installs the build packages, ~10 min)
#  - copies Fedora's Wine install to $WINE_AVID_ROOT and swaps the 7 files in
#
# The system Wine is never modified. Fedora updates will not touch the copy,
# which is intended: rerun this script after a Wine update if you want it.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ver=$(fedora_wine_version) || die "Fedora's wine-core is not installed (run scripts/00-install-deps.sh)"
say "installed Wine: $ver"
mkdir -p "$AVID_WORK_DIR"
files="$AVID_WORK_DIR/wine-files-$ver"

# Download the prebuilt files for exactly this Wine version. curl works while the
# repository is public; gh (signed in) also works when it is private.
download() {
  local tag="wine-$ver" tgz="avid-wine-files-$ver.tar.gz" dl="$AVID_WORK_DIR/download"
  rm -rf "$dl"; mkdir -p "$dl"
  local url="https://github.com/$AVID_GITHUB_REPO/releases/download/$tag"
  if ! { curl -fsSL -o "$dl/$tgz" "$url/$tgz" && curl -fsSL -o "$dl/$tgz.sha256" "$url/$tgz.sha256"; } 2>/dev/null; then
    command -v gh >/dev/null && gh release download "$tag" -R "$AVID_GITHUB_REPO" -D "$dl" \
      -p "$tgz" -p "$tgz.sha256" --clobber 2>/dev/null || return 1
  fi
  (cd "$dl" && sha256sum -c --quiet "$tgz.sha256") || die "checksum mismatch for $tgz, try again"
  rm -rf "$files"; mkdir -p "$files"
  tar -xzf "$dl/$tgz" -C "$files"
  [ "$(cat "$files/VERSION")" = "$ver" ] || die "$tgz is for Wine $(cat "$files/VERSION"), not $ver"
}

if [ "$AVID_BUILD_WINE" != 1 ] && say "downloading the patched files for Wine $ver" && download; then
  ok "downloaded the patched files for Wine $ver"
else
  if [ "$AVID_BUILD_WINE" != 1 ]; then
    warn "no prebuilt files for Wine $ver (release wine-$ver in $AVID_GITHUB_REPO), building them here"
    warn "(if Fedora has a newer Wine, 'sudo dnf upgrade wine\\*' and rerunning may find one)"
  fi
  say "installing the build packages: ${BUILD_PKGS[*]}"
  sudo dnf install -y "${BUILD_PKGS[@]}"
  "$REPO_DIR/scripts/tools/build-wine-files.sh" "$files"
fi
for d in "${WINE_PATCHED_DLLS[@]}"; do [ -f "$files/x86_64-windows/$(basename "$d")" ] || die "missing $(basename "$d") in $files"; done
for d in "${WINE_PATCHED_UNIXLIBS[@]}"; do [ -f "$files/x86_64-unix/$(basename "$d")" ] || die "missing $(basename "$d") in $files"; done

# Private Wine: a copy of Fedora's layout (Wine finds its files relative to itself).
say "creating private Wine in $WINE_AVID_ROOT"
rm -rf "$WINE_AVID_ROOT"
mkdir -p "$WINE_AVID_ROOT/bin" "$WINE_AVID_ROOT/lib64" "$WINE_AVID_ROOT/share"
cp -a --reflink=auto /usr/lib64/wine-wow64 "$WINE_AVID_ROOT/lib64/"
cp -a --reflink=auto /usr/share/wine "$WINE_AVID_ROOT/share/"
cp -a /usr/bin/wine64 /usr/bin/wineserver64 "$WINE_AVID_ROOT/bin/"
ln -sf wine64 "$WINE_AVID_ROOT/bin/wine"
ln -sf wineserver64 "$WINE_AVID_ROOT/bin/wineserver"
for d in "${WINE_PATCHED_DLLS[@]}"; do
  n=$(basename "$d")
  cp "$WINE_PE_DIR/$n" "$WINE_PE_DIR/$n.fedora"
  cp "$files/x86_64-windows/$n" "$WINE_PE_DIR/$n"
done
for d in "${WINE_PATCHED_UNIXLIBS[@]}"; do
  n=$(basename "$d")
  cp "$WINE_UNIX_DIR/$n" "$WINE_UNIX_DIR/$n.fedora"
  cp "$files/x86_64-unix/$n" "$WINE_UNIX_DIR/$n"
done
"$WINE_BIN" --version >/dev/null || die "private Wine does not start"
ok "private Wine ready: $("$WINE_BIN" --version) with patched kernel32, powrprof, mpr, winmm, netapi32, advapi32, winex11"
