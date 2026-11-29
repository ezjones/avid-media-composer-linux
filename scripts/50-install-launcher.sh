#!/usr/bin/env bash
# Step 5: launcher script + desktop menu entry.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

bin="$HOME/.local/bin/avid-media-composer"
mkdir -p "$(dirname "$bin")" "$HOME/.local/share/applications"
cat > "$bin" <<EOF
#!/usr/bin/env bash
# Avid Media Composer under the private, patched Wine.
export WINEPREFIX="$AVID_PREFIX"
export WINEDEBUG="\${WINEDEBUG:--all}"
# MediaEngineService.acf needs DLLs that live in the Editor Transcode folder.
export WINEPATH='$AME_DIR_WIN'
cd "$MC_DIR" || exit 1
exec "$WINE_BIN" ./AvidMediaComposer.exe "\$@"
EOF
chmod +x "$bin"

cat > "$HOME/.local/share/applications/avid-media-composer.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Avid Media Composer
Comment=Avid Media Composer (Wine)
Exec=$bin
Icon=applications-multimedia
Categories=AudioVideo;Video;AudioVideoEditing;
Terminal=false
StartupNotify=true
EOF
# The Avid installers make Wine create menu entries, file associations (.avb,
# .aaf, .mxf, ...), an avidlink: URL handler and a desktop shortcut. Wine writes
# them with the plain "wine" command, which is the unpatched system Wine, so
# point them at the private Wine. Wine's own "Media Composer" menu entry is
# removed (it skips the launcher's settings), and the desktop shortcut is
# replaced with the launcher's.
python3 -I - "$AVID_PREFIX" "$WINE_BIN" <<'PY'
import glob, os, re, sys
prefix, wine = sys.argv[1], sys.argv[2]
apps = os.path.expanduser("~/.local/share/applications")
pat = re.compile(r'env "WINEPREFIX=' + re.escape(prefix) + r'" wine ')
for f in glob.glob(apps + "/*.desktop") + glob.glob(apps + "/wine/**/*.desktop", recursive=True):
    s = open(f).read()
    if not pat.search(s):
        continue
    if f.endswith("/wine/Programs/Avid/Media Composer.desktop"):
        os.remove(f); continue
    open(f, "w").write(pat.sub(f'env "WINEPREFIX={prefix}" "{wine}" ', s))
PY
desk=$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")
if [ -d "$desk" ]; then
  rm -f "$desk/Avid Media Composer.lnk"
  cp "$HOME/.local/share/applications/avid-media-composer.desktop" "$desk/Avid Media Composer.desktop"
  chmod +x "$desk/Avid Media Composer.desktop"
fi
command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
ok "launcher: $bin"
ok "menu entry and desktop shortcut: Avid Media Composer"
ok "Avid file types and avidlink: links use the patched Wine"
echo
echo "First run: start Avid Link to sign in with your Avid account:"
echo "  WINEPREFIX=\"$AVID_PREFIX\" \"$WINE_BIN\" 'C:\\Program Files\\Avid\\Avid Link\\Avid Link.exe'"
