# Avid Media Composer on Linux (Wine)

Scripts, Wine patches and documentation to run **Avid Media Composer First** on
Linux under Wine, without a virtual machine.

For years, running Media Composer on Linux has been treated as out of reach.
The usual advice is a Windows virtual machine, which Avid only licenses with a
separate VM option (included in Enterprise), or dual-booting. Avid's iLok/PACE
copy protection has a long record of not working under Wine at all. We could
not find any earlier public report of Media Composer running this way.

This project runs it **natively on Linux, with no virtual machine**, using an
**officially downloaded copy activated through Avid's own Avid Link and iLok
licensing**:

- **It is the official Windows version.** The same Windows installer from
  avid.com that a Windows user downloads, installed with Avid's own MSI package.
  There is no Linux port, no repackaged build and no cracked copy.
- **Media Composer's program file is untouched.** `AvidMediaComposer.exe` was
  not decompiled, patched or modified in any form, and neither were Avid Link,
  PACE or any copy-protected component. While diagnosing, a few of Avid's DLLs
  were inspected read-only (disassembly of short code paths, to see which
  Windows calls Wine got wrong). The only file changed is `CoreUtils.dll`, as a
  temporary workaround (see [below](#the-coreutilsdll-workaround)).
- **Licensing is untouched.** You sign in with your own Avid account; PACE/iLok
  activation and protection run as Avid designed them. Nothing here bypasses,
  disables or patches the copy protection.
- **The fixes are in Wine.** Four of the five problems were gaps or wrong
  behaviour in Wine (missing Windows functions, network-drive enumeration) or a
  half-finished runtime install. They are fixed in a private Wine build and the
  prefix, not in Avid.

## Status

Tested on **Fedora 45 (x86_64)** with Fedora's Wine 11.21 (Staging) and
**Media Composer First 2026.8** (26.8.0.58987).

Only **Media Composer First** has been tested so far, because no paid licence
was available on the test machine. **Media Composer and Media Composer Ultimate**
use the same Windows installer, program files and Avid Link/iLok activation,
so they are expected to work the same way, but this has not been confirmed yet.
Reports are welcome.

### What works

| Area | Status |
|---|---|
| Installation, Avid Link sign-in, iLok/PACE activation | ✅ works |
| Projects and bins | ✅ works |
| Playback of video with audio | ✅ works |
| Editing on the timeline | ✅ works |
| Transcoding | ✅ works |
| Consolidating media | ✅ works |
| Video effects | ✅ works |
| Real-time effects playback | ✅ works |
| Rendering effects | ✅ works |
| Audio effects | ✅ works |
| Color correction | ✅ works |

Not yet tested is listed under [Known limits](#known-limits).

This repository contains **no Avid software**. You need your own Media Composer
installer from avid.com and an Avid account.

## What it takes

Five problems stand between the installer and a working Media Composer, and a
sixth made the running program lag. Each is
explained in detail in [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

| # | Symptom | Cause | Fix |
|---|---|---|---|
| 1 | `CWinAdminCredential: #UM003: 1008` | Avid signs in as a hidden local helper account; Wine has no local accounts | opt-in 3-byte patch to `CoreUtils.dll` |
| 2 | `EssentialResourceNotAvailableError` | SRT video-over-network output fails under Wine | SRT and NDI output plugins moved aside |
| 3 | stuck at `AMPIPluginDSM.avx` (hidden "AAE.dll could not be loaded") | Wine lacks 5 Windows functions | Wine patches: `kernel32`, `powrprof` |
| 4 | "AAXHost.dll could not be loaded" | `vcrun2022` leaves Wine's own C++ runtime in place | install Microsoft's runtime DLLs directly |
| 5 | stuck at "Volume Manager", 100% CPU | Wine refuses to enumerate network drives at all, so Avid retries forever | Wine patch: `mpr` |
| 6 | clicks and keys show on screen about 2 seconds late, or only after the next keypress | Wine's X11 driver copies each Direct3D frame to the window before the graphics driver has delivered it, so the screen stays one frame behind | Wine patch: `winex11` (plus `winmm`, a timer-thread fix found on the way) |

The PACE/iLok copy protection is never modified. Activation goes through Avid
Link as on Windows.

### The CoreUtils.dll workaround

Fix 1 is, for now, a workaround rather than a Wine fix. At startup Media
Composer signs in as a hidden local Windows account that Avid's installer
creates. Wine has no local user accounts, so that account can't exist. The
workaround changes 3 bytes in `CoreUtils.dll` so the check takes the path Avid
already uses for administrator accounts, which needs no helper account. It
has nothing to do with licensing or copy protection.

It is opt-in (`--patch-coreutils`), only applies to a `CoreUtils.dll` build it
recognises (checked by SHA-256), and keeps the original as `CoreUtils.dll.orig`.
The aim is to replace it with a fix in Wine itself, so Avid's files stay
untouched; the plan is in [docs/NEXT-STEPS.md](docs/NEXT-STEPS.md). Details are in
[section 1 of HOW-IT-WORKS](docs/HOW-IT-WORKS.md#1-cwinadmincredential-um003-1008).

## Install

```sh
git clone <this repo> && cd avid-media-composer-linux
./install.sh ~/Downloads/Media_Composer_<version>_Win.zip --patch-coreutils
```

Without `--patch-coreutils`, Media Composer stops at fix 1 (see
[The CoreUtils.dll workaround](#the-coreutilsdll-workaround)).

`install.sh` runs these steps, which can also be run one at a time:

| Script | Does | Needs |
|---|---|---|
| `scripts/00-install-deps.sh` | Fedora packages (Wine, winetricks, mingw, build tools) | sudo |
| `scripts/10-build-wine.sh` | private Wine in `~/.local/opt/wine-avid`: Fedora's Wine with `patches/wine/*` built in. The system Wine is not modified | about 10 min, about 2 GB |
| `scripts/20-create-prefix.sh` | prefix `~/.local/share/wineprefixes/avid-mc`, Windows 11 mode, fonts, VC++ runtimes, Microsoft's C++ DLLs, `D:` = `~/AvidMedia` | internet (Microsoft downloads) |
| `scripts/30-install-avid.sh ZIP` | Media Composer MSI, PACE License Support, Avid Link | about 15 GB |
| `scripts/40-apply-avid-fixes.sh [--patch-coreutils]` | SRT/NDI plugins aside, `Z:` drive removed, optional `CoreUtils.dll` patch | |
| `scripts/50-install-launcher.sh` | `~/.local/bin/avid-media-composer` and a menu entry | |

Paths can be changed with `WINE_AVID_ROOT`, `AVID_PREFIX`, `AVID_MEDIA_DIR` and
`AVID_WORK_DIR` (see `scripts/lib.sh`).

## First start

1. Start Avid Link and sign in (the command is printed at the end of the install).
   It starts in the tray; start it a second time to open its window.
2. Start **Avid Media Composer** from the menu, or run `avid-media-composer`.
   The first start takes a minute or two.
3. Keep media on `D:`, which is `~/AvidMedia` on the Linux side.

## Maintenance

- **Avid update:** the new version may restore `CoreUtils.dll` and the SRT/NDI
  plugins. Rerun `scripts/40-apply-avid-fixes.sh --patch-coreutils`. The
  `CoreUtils.dll` patch only applies to a build it knows (checked by SHA-256);
  a new build needs its offset found again (HOW-IT-WORKS, section 1).
- **Fedora Wine update:** the private Wine is a frozen copy and is not touched
  by dnf. To move to a newer Wine, rerun `scripts/10-build-wine.sh`. The patches
  may need refreshing for other Wine versions.
- **Undo:** delete `~/.local/opt/wine-avid`, `~/.local/share/wineprefixes/avid-mc`,
  `~/.cache/avid-media-composer-linux`, `~/.local/bin/avid-media-composer` and
  `~/.local/share/applications/avid-media-composer.desktop`.

## Known limits

- Tested only on the setup above, with Media Composer **First**. Media Composer
  and Ultimate are expected to work the same way but are unconfirmed. Avid
  hardware, shared storage and hardware licence dongles are untested; dongles
  cannot work, because their driver is a kernel driver.
- The splash says `License Type: None`, but First still runs.
- Not yet tested: the full range of export formats, Titler+, AMA linking of
  every camera format, third-party AVX plugins, long editing sessions.
- `MediaEngineService` (Interplay media engine) does not load: its OpenSSL DLLs
  are missing from Avid's package. That has no visible effect so far.

## Repository layout

```
install.sh                     runs all steps
scripts/                       the steps; lib.sh holds shared settings
scripts/tools/                 patch_coreutils.py, wnettest.c (WNet check)
patches/wine/                  the five Wine patches (apply to Wine 11.21)
docs/HOW-IT-WORKS.md           every problem: symptom, diagnosis, cause, fix
docs/DIAGNOSTICS.md            how the problems were found, for the next one
docs/NEXT-STEPS.md             planned work, starting with removing the CoreUtils.dll workaround
```

## Licences

The Wine patches are derived from Wine and fall under Wine's licence (LGPL 2.1
or later). The remaining scripts and documentation have no licence chosen yet.
Avid, Media Composer, Avid Link, PACE and iLok are trademarks of their owners;
this project is not affiliated with them.
