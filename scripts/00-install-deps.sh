#!/usr/bin/env bash
# Step 0: Fedora packages needed to run the private Wine and set up the prefix.
# Needs sudo. Everything after this step runs as your normal user.
#
# The compiler and development headers are not installed here: step 10 downloads
# the patched Wine files ready-made, and only installs the build packages
# (BUILD_PKGS in lib.sh) if it has to build them itself.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

[ -r /etc/fedora-release ] || warn "not Fedora: package names below are Fedora's, adapt them"

say "installing: ${RUNTIME_PKGS[*]}"
echo "    (check for 'Upgrading: qt6-*' in the transaction: if present, run a full"
echo "     'sudo dnf upgrade --refresh' first so the desktop's Qt packages stay in step)"
sudo dnf install "${RUNTIME_PKGS[@]}"
ok "dependencies installed"
