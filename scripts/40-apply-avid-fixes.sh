#!/usr/bin/env bash
# Step 4: changes to Avid's own installation and the prefix.
#
#  a) Move the SRT and NDI Open I/O plugins out of AVX2_Plug-Ins. Avid picks SRT
#     as its video output, SRT fails to start under Wine, and Avid quits with
#     "EssentialResourceNotAvailableError". Neither is needed for local editing.
#     (Moved to Program Files/Avid/disabled-plugins, nothing is deleted.)
#
#  b) Remove Wine's Z: drive (= the whole Linux filesystem) so Avid's volume
#     manager only sees C: and D: (your media folder), not all of /.
#
#  c) Create Avid's helper account. At startup Media Composer signs in as a
#     hidden local account that Utilities/CreateUser/CreateUser.exe creates at
#     install time; without it Avid stops with "CWinAdminCredential: #UM003: 1008".
#     The private Wine treats such accounts as other names for the one Wine user
#     (patches/wine/0006), so Avid's own tool works. It is run again here because
#     Wine reports the installer's run of it as successful even when it did nothing.
#     No Avid file is modified. A CoreUtils.dll patched by an earlier version of
#     these scripts is put back to Avid's original.
#
# Usage: 40-apply-avid-fixes.sh
set -euo pipefail
source "$(dirname "$0")/lib.sh"
[ -d "$MC_DIR" ] || die "Media Composer not installed, run scripts/30-install-avid.sh"

dis="$AVID_PREFIX/drive_c/Program Files/Avid/disabled-plugins"
mkdir -p "$dis"
for f in OpenIO_SRT.acf OpenIO_NDI.acf; do
  if [ -f "$MC_DIR/AVX2_Plug-Ins/$f" ]; then mv "$MC_DIR/AVX2_Plug-Ins/$f" "$dis/"; ok "disabled $f"
  elif [ -f "$dis/$f" ]; then ok "$f already disabled"
  else warn "$f not found (different Avid version?)"; fi
done

rm -f "$AVID_PREFIX/dosdevices/z:" && ok "Z: drive removed (only C: and D: remain)"

if [ -f "$MC_DIR/CoreUtils.dll.orig" ] && ! cmp -s "$MC_DIR/CoreUtils.dll" "$MC_DIR/CoreUtils.dll.orig"; then
  cp "$MC_DIR/CoreUtils.dll.orig" "$MC_DIR/CoreUtils.dll" && ok "CoreUtils.dll put back to Avid's original"
fi

cu="$AVID_PREFIX/drive_c/Program Files/Avid/Utilities/CreateUser"
[ -f "$cu/CreateUser.exe" ] || die "CreateUser.exe not found in $cu (different Avid version?)"
say "creating Avid's helper account (CreateUser.exe -replace)"
(cd "$cu" && pwine CreateUser.exe -replace > "$AVID_WORK_DIR/createuser.log" 2>&1) \
  || die "CreateUser.exe failed, see $AVID_WORK_DIR/createuser.log"
"$WINESERVER_BIN" -k 2>/dev/null || true   # flush the registry to disk
for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -x -u "$USER" wineserver >/dev/null || break; sleep 1; done
grep -q '^\[Software\\\\Avid Technology\\\\User Mode\]' "$AVID_PREFIX/system.reg" \
  || die "CreateUser.exe did not store the account (is the private Wine built with patches/wine/0006?), see $AVID_WORK_DIR/createuser.log"
ok "helper account created"
