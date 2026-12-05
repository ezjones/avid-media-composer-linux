# Shared settings for all steps. Sourced, not executed.
# Every path can be overridden from the environment.

: "${WINE_AVID_ROOT:=$HOME/.local/opt/wine-avid}"            # private, patched Wine
: "${AVID_PREFIX:=$HOME/.local/share/wineprefixes/avid-mc}"  # Wine prefix for Avid
: "${AVID_MEDIA_DIR:=$HOME/AvidMedia}"                       # becomes drive D:
: "${AVID_WORK_DIR:=$HOME/.cache/avid-media-composer-linux}" # downloads, build tree, unpacked installer
: "${AVID_GITHUB_REPO:=ezjones/avid-media-composer-linux}"   # where the prebuilt Wine files are published
: "${AVID_BUILD_WINE:=0}"                                    # 1 = build the Wine files here instead of downloading them

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WINE_BIN="$WINE_AVID_ROOT/bin/wine"
WINESERVER_BIN="$WINE_AVID_ROOT/bin/wineserver"
WINE_PE_DIR="$WINE_AVID_ROOT/lib64/wine-wow64/wine/x86_64-windows"
WINE_UNIX_DIR="$WINE_AVID_ROOT/lib64/wine-wow64/wine/x86_64-unix"
MC_DIR_WIN='C:\Program Files\Avid\Avid Media Composer'
MC_DIR="$AVID_PREFIX/drive_c/Program Files/Avid/Avid Media Composer"
AME_DIR_WIN='C:\Program Files\Avid\Editor Transcode\Avid Interplay AME'

# Fedora packages. RUNTIME_PKGS are always installed (step 00). BUILD_PKGS are only
# needed to build the patched Wine files here, when no prebuilt set exists for the
# installed Wine (step 10 installs them then) and in CI.
RUNTIME_PKGS=(
  wine wine-dxvk winetricks           # Fedora's Wine (the private copy is made from it)
  msitools cabextract 7zip            # unpack MSI / cab / zip installers
  icoutils                            # extract the launcher icon from AvidMediaComposer.exe
  libXdamage                          # the patched X11 driver tracks frame arrival with XDamage
  python3 curl
)
BUILD_PKGS=(
  mingw64-gcc                         # cross compiler for Wine's Windows-side DLLs
  gcc make flex bison perl pkgconf    # host tools Wine's build needs
  patch tar xz gzip rpm cpio          # unpack the source package and apply the patches
  # headers for Wine's X11 driver (winex11.so), so the rebuilt driver has every feature of Fedora's
  libX11-devel libXext-devel libXcomposite-devel libXcursor-devel libXi-devel libXrandr-devel
  libXrender-devel libXinerama-devel libXfixes-devel libXxf86vm-devel libxkbcommon-devel
  libglvnd-devel vulkan-loader-devel
)
# The files of Fedora's Wine that the patches change (paths in Wine's build tree).
WINE_PATCHED_DLLS=(dlls/kernel32/x86_64-windows/kernel32.dll dlls/powrprof/x86_64-windows/powrprof.dll
                   dlls/mpr/x86_64-windows/mpr.dll dlls/winmm/x86_64-windows/winmm.dll
                   dlls/netapi32/x86_64-windows/netapi32.dll dlls/advapi32/x86_64-windows/advapi32.dll)
WINE_PATCHED_UNIXLIBS=(dlls/winex11.drv/winex11.so)

# Fedora's Wine version-release, e.g. 11.21-1.fc45. The prebuilt files match exactly one.
fedora_wine_version() { rpm -q --qf '%{VERSION}-%{RELEASE}' wine-core 2>/dev/null; }

export WINEPREFIX="$AVID_PREFIX"
export WINEARCH=win64

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m ok\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merr\033[0m %s\n' "$*" >&2; exit 1; }

need() { for t in "$@"; do command -v "$t" >/dev/null || die "missing tool: $t (run scripts/00-install-deps.sh)"; done; }

# Run the private Wine quietly.
pwine() { WINEDEBUG="${WINEDEBUG:--all}" "$WINE_BIN" "$@"; }
