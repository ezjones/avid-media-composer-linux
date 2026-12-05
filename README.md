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
  Windows calls Wine got wrong). No Avid file is modified.
- **Licensing is untouched.** You sign in with your own Avid account; PACE/iLok
  activation and protection run as Avid designed them. Nothing here bypasses,
  disables or patches the copy protection.
- **The fixes are in Wine.** The problems were gaps or wrong behaviour in Wine
  (missing Windows functions, no local accounts, network-drive enumeration, late
  screen updates), a half-finished runtime install, or a plugin choice. They are fixed in a private Wine build and the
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
| 1 | `CWinAdminCredential: #UM003: 1008` | Avid signs in as a hidden local helper account; Wine has no local accounts | Wine patch: `netapi32`, `advapi32` (created accounts become names for the one Wine user); Avid's `CreateUser.exe` is run again |
| 2 | `EssentialResourceNotAvailableError` | SRT video-over-network output fails under Wine | SRT and NDI output plugins moved aside |
| 3 | stuck at `AMPIPluginDSM.avx` (hidden "AAE.dll could not be loaded") | Wine lacks 5 Windows functions | Wine patches: `kernel32`, `powrprof` |
| 4 | "AAXHost.dll could not be loaded" | `vcrun2022` leaves Wine's own C++ runtime in place | install Microsoft's runtime DLLs directly |
| 5 | stuck at "Volume Manager", 100% CPU | Wine refuses to enumerate network drives at all, so Avid retries forever | Wine patch: `mpr` |
| 6 | clicks and keys show on screen about 2 seconds late, or only after the next keypress | Wine's X11 driver copies each Direct3D frame to the window before the graphics driver has delivered it, so the screen stays one frame behind | Wine patch: `winex11` (plus `winmm`, a timer-thread fix found on the way) |

The PACE/iLok copy protection is never modified. Activation goes through Avid
Link as on Windows.

## Install

```sh
git clone <this repo> && cd avid-media-composer-linux
./install.sh ~/Downloads/Media_Composer_<version>_Win.zip
```

`install.sh` runs these steps, which can also be run one at a time:

| Script | Does | Needs |
|---|---|---|
| `scripts/00-install-deps.sh` | Fedora packages (Wine, winetricks, mingw, build tools) | sudo |
| `scripts/10-build-wine.sh` | private Wine in `~/.local/opt/wine-avid`: Fedora's Wine with `patches/wine/*` built in. The system Wine is not modified | about 10 min, about 2 GB |
| `scripts/20-create-prefix.sh` | prefix `~/.local/share/wineprefixes/avid-mc`, Windows 11 mode, fonts, VC++ runtimes, Microsoft's C++ DLLs, `D:` = `~/AvidMedia` | internet (Microsoft downloads) |
| `scripts/30-install-avid.sh ZIP` | Media Composer MSI, PACE License Support, Avid Link | about 15 GB |
| `scripts/40-apply-avid-fixes.sh` | SRT/NDI plugins aside, `Z:` drive removed, Avid's helper account created with its own `CreateUser.exe` | |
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

- **Avid update:** the new version may restore the SRT/NDI plugins. Rerun
  `scripts/40-apply-avid-fixes.sh`.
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
scripts/tools/                 wnettest.c (WNet check)
patches/wine/                  the six Wine patches (apply to Wine 11.21)
docs/HOW-IT-WORKS.md           every problem: symptom, diagnosis, cause, fix
docs/DIAGNOSTICS.md            how the problems were found, for the next one
docs/NEXT-STEPS.md             planned work
```

## Licences

The Wine patches are derived from Wine and fall under Wine's licence (LGPL 2.1
or later). The remaining scripts and documentation have no licence chosen yet.
Avid, Media Composer, Avid Link, PACE and iLok are trademarks of their owners;
this project is not affiliated with them.
