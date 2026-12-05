#!/usr/bin/env bash
# Step 0: Fedora packages needed to build the private Wine and set up the prefix.
# Needs sudo. Everything after this step runs as your normal user.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

[ -r /etc/fedora-release ] || warn "not Fedora: package names below are Fedora's, adapt them"

PKGS=(
  wine wine-dxvk winetricks           # Fedora's Wine (the private copy is made from it)
  msitools cabextract 7zip            # unpack MSI / cab / zip installers
  icoutils                            # extract the launcher icon from AvidMediaComposer.exe
  mingw64-gcc                         # cross compiler for Wine's Windows-side DLLs
  gcc make flex bison perl pkgconf    # host tools Wine's build needs
  python3 rpm cpio                    # rpm2cpio + cpio unpack the source package
  # headers for Wine's X11 driver (winex11.so), so the rebuilt driver has every feature of Fedora's
  libX11-devel libXext-devel libXcomposite-devel libXcursor-devel libXi-devel libXrandr-devel
  libXrender-devel libXinerama-devel libXfixes-devel libXxf86vm-devel libxkbcommon-devel
  libglvnd-devel vulkan-loader-devel
  libXdamage                          # runtime: the patched driver tracks frame arrival with XDamage
)

say "installing: ${PKGS[*]}"
echo "    (check for 'Upgrading: qt6-*' in the transaction: if present, run a full"
echo "     'sudo dnf upgrade --refresh' first so the desktop's Qt packages stay in step)"
sudo dnf install "${PKGS[@]}"
ok "dependencies installed"
