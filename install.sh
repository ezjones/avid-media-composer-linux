#!/usr/bin/env bash
# Runs every step in order. Each step can also be run on its own from scripts/.
#
# Usage: ./install.sh /path/to/Media_Composer_<version>_Win.zip [--patch-coreutils]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/scripts/lib.sh"

zip=${1:-}; shift || true
[ -f "$zip" ] || die "usage: $0 /path/to/Media_Composer_<version>_Win.zip [--patch-coreutils]"
mkdir -p "$AVID_WORK_DIR"

"$here/scripts/00-install-deps.sh"
"$here/scripts/10-build-wine.sh"
"$here/scripts/20-create-prefix.sh"
"$here/scripts/30-install-avid.sh" "$zip"
"$here/scripts/40-apply-avid-fixes.sh" "$@"
"$here/scripts/50-install-launcher.sh"
ok "done. Sign in with Avid Link (see above), then start 'Avid Media Composer'."
