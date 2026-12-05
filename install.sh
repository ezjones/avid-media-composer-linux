#!/usr/bin/env bash
# Avid Media Composer on Linux: the one script that does everything.
#
# Usage: ./install.sh /path/to/Media_Composer_<version>_Win.zip
#
# The zip is Avid's own Windows installer, downloaded from your account at
# avid.com. Nothing of Avid's is in this repository.
#
# What it does, in order. Every step is a script in scripts/ that can also be
# run on its own, and is safe to run again:
#
#   00-install-deps.sh      Fedora packages: Wine, DXVK, winetricks and the tools
#                           to unpack installers. Needs sudo.
#   10-get-wine.sh          A private copy of Fedora's Wine in ~/.local/opt/wine-avid
#                           with the 7 files patches/wine/ changes swapped in,
#                           downloaded ready-made for your Wine version (built
#                           here only if none exist, which also needs sudo).
#                           The system Wine is not touched.
#   20-create-prefix.sh     The Wine prefix (the "Windows installation" Avid
#                           lives in): Windows 11 mode, fonts, Microsoft's C++
#                           runtimes, drive D: for media.
#   30-install-avid.sh ZIP  Avid's installers, unmodified: Media Composer, PACE
#                           License Support, Avid Link.
#   40-apply-avid-fixes.sh  Moves two network-output plugins aside, removes
#                           drive Z:, and runs Avid's own CreateUser.exe to
#                           create the helper account Avid signs in with.
#   50-install-launcher.sh  The avid-media-composer command, menu entry and
#                           desktop shortcut, with Avid's icon.
#   60-verify.sh            Checks that every fix is in place. Changes nothing.
#
# The fixes themselves (docs/HOW-IT-WORKS.md has the full story of each):
#
#   fix 1  "#UM003: 1008" at startup     Wine: netapi32, advapi32   (step 10, 40)
#   fix 2  "EssentialResourceNotAvailable" SRT/NDI plugins aside     (step 40)
#   fix 3  "AAE.dll could not be loaded" Wine: kernel32, powrprof   (step 10)
#   fix 4  "AAXHost.dll could not be loaded" Microsoft's C++ runtime (step 20)
#   fix 5  hang at "Volume Manager"      Wine: mpr                  (step 10)
#   fix 6  interface 2 seconds behind    Wine: winex11, winmm       (step 10)
#
# No Avid file is modified, and licensing (Avid Link, PACE/iLok) is not touched.
#
# Settings: WINE_AVID_ROOT, AVID_PREFIX, AVID_MEDIA_DIR, AVID_WORK_DIR can be
# set in the environment to change where things go (defaults in scripts/lib.sh).
# AVID_BUILD_WINE=1 builds the Wine files from source instead of downloading them.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/scripts/lib.sh"

zip=${1:-}
[ -f "$zip" ] || die "usage: $0 /path/to/Media_Composer_<version>_Win.zip"
mkdir -p "$AVID_WORK_DIR"

"$here/scripts/00-install-deps.sh"
"$here/scripts/10-get-wine.sh"
"$here/scripts/20-create-prefix.sh"
"$here/scripts/30-install-avid.sh" "$zip"
"$here/scripts/40-apply-avid-fixes.sh"
"$here/scripts/50-install-launcher.sh"
"$here/scripts/60-verify.sh"
ok "done. Start 'Avid Link' from the menu and sign in, then start 'Avid Media Composer'."
