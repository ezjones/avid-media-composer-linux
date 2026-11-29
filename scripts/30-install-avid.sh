#!/usr/bin/env bash
# Step 3: install Media Composer, PACE License Support and Avid Link.
#
# Usage: 30-install-avid.sh /path/to/Media_Composer_<version>_Win.zip
#
# The zip comes from avid.com with your own Avid account. Avid's setup.exe is
# skipped: each part is installed directly so a failure has one clear cause.
# The Sentinel USB dongle driver is not installed (kernel driver, Wine cannot
# load it, only needed for hardware dongles).
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need 7z
zip=${1:-}; [ -f "$zip" ] || die "usage: $0 /path/to/Media_Composer_<version>_Win.zip"
[ -d "$AVID_PREFIX/drive_c" ] || die "prefix missing, run scripts/20-create-prefix.sh"

inst="$AVID_WORK_DIR/installer"
if [ ! -d "$inst/MediaComposer" ]; then
  say "unpacking $(basename "$zip") (about 9 GB)"
  rm -rf "$inst"; mkdir -p "$inst"
  7z x -y -bso0 -bsp0 -o"$inst" "$zip"
fi
base="$inst/MediaComposer/Installers/MediaComposer"
[ -f "$base/Avid Media Composer.msi" ] || die "unexpected installer layout in $inst"
log_win=$(pwine winepath -w "$AVID_WORK_DIR")

say "installing Media Composer (MSI, silent; takes a few minutes)"
set +e
(cd "$base" && pwine msiexec /i "Avid Media Composer.msi" /qn '/l*v' "$log_win\\msi.log" NOTADDREMOVE=1)
rc=$?
set -e
# 0 = success, 3010 = success + reboot required (shows up as 194 = 3010 mod 256)
case $rc in 0|194) ok "Media Composer installed (exit $rc)";; *) die "msiexec exit $rc, see $AVID_WORK_DIR/msi.log";; esac

say "installing PACE License Support (silent, with Avid's answer file)"
pace=$(find "$base/ISSetupPrerequisites" -maxdepth 1 -type d -name 'PACE License Support*' | head -1)
[ -n "$pace" ] || die "PACE License Support not found in the installer"
iss=$(pwine winepath -w "$pace/License Support Win64.iss")
(cd "$pace" && pwine "License Support Win64.exe" /s /f1"$iss" /f2'C:\pace-install.log')
grep -q 'ResultCode=0' "$AVID_PREFIX/drive_c/pace-install.log" || die "PACE install failed, see drive_c/pace-install.log"
ok "PACE installed"

say "installing Avid Link (silent)"
(cd "$base/ISSetupPrerequisites/AvidLink" && pwine AvidLinkSetup.exe /s /v'/qn')
[ -f "$AVID_PREFIX/drive_c/Program Files/Avid/Avid Link/Avid Link.exe" ] || die "Avid Link not installed"
ok "Avid Link installed"

say "restarting the prefix (the MSI asked for a reboot)"
pwine wineboot -r
ok "Avid installed"
