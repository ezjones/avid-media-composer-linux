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
# ScriptSync and phonetic search use Avid's embedded Elasticsearch, installed as
# the service "AvidSearchDB". Under Wine Media Composer does not start it, and the
# phonetic indexer then logs "Indexing Database is not running" and never retries,
# so the service has to be up first. AVID_SEARCH_SERVICE=0 skips this. (The port
# is read with ss, from iproute; without ss the service is left alone.)
search_listening() { ss -tln 2>/dev/null | grep -q ':9281 '; }
if [ "\${AVID_SEARCH_SERVICE:-1}" != 0 ] && command -v ss >/dev/null && ! search_listening; then
  state=\$(timeout 10 "$WINE_BIN" sc query AvidSearchDB 2>/dev/null); rc=\$?
  # No STATE line means the service is not installed: nothing to start or wait
  # for. A timeout (124) is no answer at all, so the service is started anyway.
  if [[ \$state != *RUNNING* ]] && { [[ \$state == *STATE* ]] || [ "\$rc" -eq 124 ]; }; then
    # \`sc start\` can hang, so it runs in the background and the port is the signal.
    nohup timeout 30 "$WINE_BIN" sc start AvidSearchDB >/dev/null 2>&1 &
    start_pid=\$!
    for _ in \$(seq 1 30); do
      search_listening && break
      sleep 2
      # \`sc start\` has returned and the service is stopped again: the start failed.
      if ! kill -0 "\$start_pid" 2>/dev/null \\
         && timeout 5 "$WINE_BIN" sc query AvidSearchDB 2>/dev/null | grep -q STOPPED; then
        break
      fi
    done
    search_listening || echo "avid-media-composer: Avid's search service (AvidSearchDB) did not start; ScriptSync and phonetic search will not work" >&2
  fi
fi
cd "$MC_DIR" || exit 1
exec "$WINE_BIN" ./AvidMediaComposer.exe "\$@"
EOF
chmod +x "$bin"

# Icon: taken from the user's own AvidMediaComposer.exe (nothing of Avid's is shipped here).
icon=applications-multimedia
if command -v wrestool >/dev/null && command -v icotool >/dev/null; then
  tmp=$(mktemp -d)
  if wrestool -x -t 14 -n 00_MCAPPICON -o "$tmp/mc.ico" "$MC_DIR/AvidMediaComposer.exe" 2>/dev/null \
     && icotool -x -o "$tmp" "$tmp/mc.ico" 2>/dev/null; then
    for f in "$tmp"/*.png; do
      sz=$(basename "$f" | sed -E 's/.*_([0-9]+)x[0-9]+x[0-9]+\.png/\1/')
      d="$HOME/.local/share/icons/hicolor/${sz}x${sz}/apps"
      mkdir -p "$d" && cp "$f" "$d/avid-media-composer.png"
    done
    icon=avid-media-composer
    ok "icon installed from AvidMediaComposer.exe"
  else
    warn "could not extract the icon from AvidMediaComposer.exe, using a generic one"
  fi
  rm -rf "$tmp"
else
  warn "icoutils not installed, using a generic icon"
fi

cat > "$HOME/.local/share/applications/avid-media-composer.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Avid Media Composer
Comment=Avid Media Composer (Wine)
Exec=$bin
Icon=$icon
Categories=AudioVideo;Video;AudioVideoEditing;
Terminal=false
StartupNotify=true
StartupWMClass=avidmediacomposer.exe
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
echo "First run: start Avid Link from the menu (Wine > Programs > Avid) and sign in with your"
echo "Avid account to activate your licence. From a terminal:"
echo "  WINEPREFIX=\"$AVID_PREFIX\" \"$WINE_BIN\" 'C:\\Program Files\\Avid\\Avid Link\\Avid Link.exe'"
