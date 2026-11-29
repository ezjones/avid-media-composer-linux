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
#  c) OPTIONAL, opt-in: patch 3 bytes in CoreUtils.dll so its startup privilege
#     check takes Avid's own "genuine administrator" path. Without it Avid stops
#     with "CWinAdminCredential: #UM003: 1008": it always signs in as a hidden
#     local helper account (created by CreateUser.exe at install), and Wine has
#     no local user accounts. This changes Avid's file; Avid's licence terms most
#     likely do not allow that, so it is your decision. It does not touch
#     licensing, activation or copy protection. See docs/HOW-IT-WORKS.md.
#
# Usage: 40-apply-avid-fixes.sh [--patch-coreutils]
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

if [ "${1:-}" = "--patch-coreutils" ]; then
  python3 -I "$REPO_DIR/scripts/tools/patch_coreutils.py" "$MC_DIR/CoreUtils.dll"
else
  warn "CoreUtils.dll not patched: Media Composer will stop with '#UM003: 1008'."
  warn "Rerun with --patch-coreutils if you accept modifying that Avid file."
fi
