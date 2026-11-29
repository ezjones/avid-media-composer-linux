#!/usr/bin/env bash
# Step 2: create the Wine prefix Avid runs in.
#
#  - 64-bit prefix, Windows reported as Windows 11
#  - core fonts, Visual C++ 2008/2013/2015-2022 runtimes (winetricks)
#  - Microsoft's real 64-bit C++ runtime DLLs copied in by hand: under Wine the
#    vcrun2022 installer leaves Wine's own msvcp140 / msvcp140_2 / vcruntime140_1
#    in place (Wine's builtins report a newer version), and Avid's PACE-protected
#    AAXHost.dll needs C++ functions only Microsoft's msvcp140 has.
#  - drives: D: = $AVID_MEDIA_DIR (Z: is removed later, in step 4, because the
#    installers in step 3 still reach the unpacked files through Z:).
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need winetricks cabextract
[ -x "$WINE_BIN" ] || die "private Wine missing, run scripts/10-build-wine.sh"

if [ -d "$AVID_PREFIX/drive_c" ]; then
  warn "prefix exists: $AVID_PREFIX (leaving it; delete it to start over)"
else
  say "creating prefix $AVID_PREFIX"
  mkdir -p "$(dirname "$AVID_PREFIX")"
  pwine wineboot -i
fi

# winetricks must use the private Wine too.
export WINE="$WINE_BIN" WINESERVER="$WINESERVER_BIN"
say "winetricks: win11 corefonts vcrun2008 vcrun2013 vcrun2022 (downloads from Microsoft)"
WINEDEBUG=-all winetricks -q win11 corefonts vcrun2008 vcrun2013 vcrun2022 > "$AVID_WORK_DIR/winetricks.log" 2>&1 \
  || die "winetricks failed, see $AVID_WORK_DIR/winetricks.log"

say "installing Microsoft's 64-bit C++ runtime DLLs over Wine's builtin copies"
redist="$HOME/.cache/winetricks/vcrun2022/vc_redist.x64.exe"
[ -f "$redist" ] || die "not found: $redist"
x="$AVID_WORK_DIR/vcredist-x64"; rm -rf "$x"; mkdir -p "$x/outer" "$x/inner"
cabextract -q -d "$x/outer" "$redist"
for c in "$x"/outer/*; do cabextract -q -d "$x/inner" "$c" 2>/dev/null || true; done
sys32="$AVID_PREFIX/drive_c/windows/system32"
n=0
for f in "$x"/inner/*.dll_amd64; do
  name=$(basename "$f" _amd64)
  case $name in mfc*) continue ;; esac
  cp -f "$f" "$sys32/$name"; n=$((n+1))
done
for name in msvcp140 msvcp140_2 vcruntime140_1; do
  grep -q 'Wine builtin' "$sys32/$name.dll" && die "$name.dll is still Wine's builtin"
done
ok "$n runtime DLLs installed (msvcp140, msvcp140_2, vcruntime140_1 verified as Microsoft's)"

say "drives: D: -> $AVID_MEDIA_DIR"
mkdir -p "$AVID_MEDIA_DIR"
dd="$AVID_PREFIX/dosdevices"
ln -sfn "$AVID_MEDIA_DIR" "$dd/d:"
# Placeholder volume devices so \\.\C: and \\.\D: can be opened for volume queries.
# Not proven necessary (the real volume-scan hang was the mpr fix), kept because it is harmless.
: > "$AVID_PREFIX/c-volume.img"; : > "$AVID_PREFIX/d-volume.img"
ln -sfn ../c-volume.img "$dd/c::"; ln -sfn ../d-volume.img "$dd/d::"
ok "prefix ready"
