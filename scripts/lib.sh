# Shared settings for all steps. Sourced, not executed.
# Every path can be overridden from the environment.

: "${WINE_AVID_ROOT:=$HOME/.local/opt/wine-avid}"            # private, patched Wine
: "${AVID_PREFIX:=$HOME/.local/share/wineprefixes/avid-mc}"  # Wine prefix for Avid
: "${AVID_MEDIA_DIR:=$HOME/AvidMedia}"                       # becomes drive D:
: "${AVID_WORK_DIR:=$HOME/.cache/avid-media-composer-linux}" # downloads, build tree, unpacked installer

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WINE_BIN="$WINE_AVID_ROOT/bin/wine"
WINESERVER_BIN="$WINE_AVID_ROOT/bin/wineserver"
WINE_PE_DIR="$WINE_AVID_ROOT/lib64/wine-wow64/wine/x86_64-windows"
WINE_UNIX_DIR="$WINE_AVID_ROOT/lib64/wine-wow64/wine/x86_64-unix"
MC_DIR_WIN='C:\Program Files\Avid\Avid Media Composer'
MC_DIR="$AVID_PREFIX/drive_c/Program Files/Avid/Avid Media Composer"
AME_DIR_WIN='C:\Program Files\Avid\Editor Transcode\Avid Interplay AME'

export WINEPREFIX="$AVID_PREFIX"
export WINEARCH=win64

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m ok\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merr\033[0m %s\n' "$*" >&2; exit 1; }

need() { for t in "$@"; do command -v "$t" >/dev/null || die "missing tool: $t (run scripts/00-install-deps.sh)"; done; }

# Run the private Wine quietly.
pwine() { WINEDEBUG="${WINEDEBUG:--all}" "$WINE_BIN" "$@"; }
