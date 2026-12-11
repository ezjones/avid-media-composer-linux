#!/usr/bin/env bash
# Step 6: check that every fix is in place. Changes nothing; safe to run any time.
#
# It checks the three places the fixes live in (see docs/HOW-IT-WORKS.md):
#
#  1. the private Wine: each patched file is installed, differs from Fedora's
#     original (kept beside it as <name>.fedora) and contains its patch
#  2. the prefix: Microsoft's C++ runtime, drives, Avid's helper account
#  3. Avid's installation: the two network-output plugins are moved aside, and
#     nothing of Avid's is modified
#
# Exit status is 0 when everything passes, 1 otherwise.
set -uo pipefail
source "$(dirname "$0")/lib.sh"

need strings sha256sum cmp

fails=0
pass() { ok "$*"; }
fail() { printf '\033[1;31mFAIL\033[0m %s\n' "$*"; fails=$((fails+1)); }
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then pass "$what"; else fail "$what"; fi; }
has_ascii() { strings -a "$1" | grep -c -- "$2" >/dev/null; }      # text in a Unix library or export table (no grep -q: with pipefail an early exit would fail the pipe)
has_utf16() { strings -a -e l "$1" | grep -c -- "$2" >/dev/null; } # text in a Windows DLL (UTF-16)

say "1. private Wine: $WINE_AVID_ROOT"
check "private Wine starts ($("$WINE_BIN" --version 2>/dev/null || echo '?'))" "$WINE_BIN" --version
patched() { # file, marker kind, marker, what the patch is for
  local f=$1 kind=$2 marker=$3 why=$4 n; n=$(basename "$f")
  if [ ! -f "$f" ]; then fail "$n: missing"; return; fi
  if [ ! -f "$f.fedora" ]; then fail "$n: no .fedora backup, so it is Fedora's unpatched file"; return; fi
  if cmp -s "$f" "$f.fedora"; then fail "$n: identical to Fedora's, patch not installed"; return; fi
  if [ -n "$marker" ] && ! "has_$kind" "$f" "$marker"; then fail "$n: patch marker '$marker' not found"; return; fi
  pass "$n patched: $why"
}
patched "$WINE_PE_DIR/kernel32.dll"  ascii GetProcessorSystemCycleTime "functions Avid's audio engine needs (fix 3)"
patched "$WINE_PE_DIR/powrprof.dll"  ascii PowerDuplicateScheme        "power-scheme functions Avid's audio engine needs (fix 3)"
patched "$WINE_PE_DIR/mpr.dll"       ""    ""                          "empty network-drive list instead of an error (fix 5)"
patched "$WINE_PE_DIR/winmm.dll"     ""    ""                          "timer thread kept alive between timers (fix 6)"
patched "$WINE_PE_DIR/netapi32.dll"  utf16 'Wine\\LocalUsers'          "created accounts are recorded (fix 1)"
patched "$WINE_PE_DIR/advapi32.dll"  utf16 'Wine\\LocalUsers'          "recorded accounts can be looked up and signed in (fix 1)"
patched "$WINE_UNIX_DIR/winex11.so"  ascii libXdamage.so.1             "frames are shown when they arrive (fix 6)"
patched "$WINE_UNIX_DIR/winex11.so"  ascii 'client surface(s) of window' "windows are drawn again after a workspace switch (fix 7)"
check "libXdamage.so.1 is installed (the X11 driver loads it at run time)" sh -c 'ldconfig -p | grep -q "libXdamage\.so\.1 "'

say "2. prefix: $AVID_PREFIX"
sys32="$AVID_PREFIX/drive_c/windows/system32"
if [ ! -d "$AVID_PREFIX/drive_c" ]; then
  fail "prefix does not exist"
else
  for name in msvcp140 msvcp140_2 vcruntime140_1; do
    if [ -f "$sys32/$name.dll" ] && ! grep -q 'Wine builtin' "$sys32/$name.dll"; then pass "$name.dll is Microsoft's (fix 4)"
    else fail "$name.dll is missing or still Wine's builtin (fix 4)"; fi
  done
  check "D: points to a folder ($(readlink "$AVID_PREFIX/dosdevices/d:" 2>/dev/null || echo '?'))" test -d "$AVID_PREFIX/dosdevices/d:/"
  check "Z: (the whole Linux filesystem) is not mapped" test ! -e "$AVID_PREFIX/dosdevices/z:"
  # The registry file on disk is only current when no Wine process of this prefix is running.
  reg="$AVID_PREFIX/system.reg"
  if grep -q '^\[Software\\\\Avid Technology\\\\User Mode\]' "$reg" 2>/dev/null \
     && grep -q '^\[Software\\\\Wine\\\\LocalUsers\]' "$reg" 2>/dev/null; then
    pass "Avid's helper account exists (CreateUser.exe stored its login; fix 1)"
  else
    fail "Avid's helper account is missing: run scripts/40-apply-avid-fixes.sh (quit Avid first)"
  fi
fi

say "3. Avid's installation"
if [ ! -f "$MC_DIR/AvidMediaComposer.exe" ]; then
  fail "Media Composer is not installed in the prefix"
else
  for f in OpenIO_SRT.acf OpenIO_NDI.acf; do
    check "$f is moved aside, not deleted (fix 2)" test ! -e "$MC_DIR/AVX2_Plug-Ins/$f"
  done
  # Earlier versions of these scripts changed 3 bytes in CoreUtils.dll. That is gone.
  if [ -f "$MC_DIR/CoreUtils.dll.orig" ] && ! cmp -s "$MC_DIR/CoreUtils.dll" "$MC_DIR/CoreUtils.dll.orig"; then
    fail "CoreUtils.dll differs from Avid's original: run scripts/40-apply-avid-fixes.sh"
  elif [ "$(sha256sum "$MC_DIR/CoreUtils.dll" | cut -d' ' -f1)" = 458e3f0934a79624983796749ef6bc767d17070e4af9775bd8ff01a9255aeb81 ]; then
    fail "CoreUtils.dll is the old patched build and no original is kept: reinstall Media Composer"
  else
    pass "CoreUtils.dll is Avid's original: no Avid file is modified"
  fi
  check "Avid Link is installed" test -f "$AVID_PREFIX/drive_c/Program Files/Avid/Avid Link/Avid Link.exe"
  # ScriptSync's search service. Read from the registry file, so that this script starts no
  # Wine process. Not a failure when absent: it is Avid's own component, not one of the fixes.
  if grep -qiE '^\[System\\\\(CurrentControlSet|ControlSet[0-9]+)\\\\Services\\\\AvidSearchDB\]' "$AVID_PREFIX/system.reg" 2>/dev/null; then
    pass "Avid's search service is installed (ScriptSync and phonetic search; the launcher starts it)"
  else
    warn "Avid's search service (AvidSearchDB) is not installed: ScriptSync and phonetic search will not work"
  fi
fi
check "launcher exists (~/.local/bin/avid-media-composer)" test -x "$HOME/.local/bin/avid-media-composer"

echo
if [ "$fails" -eq 0 ]; then ok "all checks passed"; else die "$fails check(s) failed"; fi
