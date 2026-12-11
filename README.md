# Avid Media Composer on Linux (Wine)

[![Avid Media Composer's logo and Tux, the Linux penguin, in front of a Media Composer timeline. Click to watch the demo on YouTube](docs/images/banner.png)](https://youtu.be/A-kSOs17gh0)

▶ **[Watch the demo on YouTube: Avid Media Composer running directly on Linux](https://youtu.be/A-kSOs17gh0)**

This repository contains a way to make **Avid Media Composer run directly on
Linux**: no virtual machine, no dual boot, no second computer.

For editors who work on Linux, this has been the holy grail. Media Composer is
the editing system much of film and television is cut on, and it has never had
a Linux version. Running the Windows version under Wine was widely regarded as
somewhere between very difficult and impossible. It leans on an unusually large
number of Windows components: its own installer and helper services, a hidden
Windows user account, several generations of Microsoft runtimes, Direct3D, a
separate audio engine, and iLok/PACE copy protection, which has a long record
of not working under Wine. The usual advice was a Windows virtual machine,
which Avid only licenses with a separate VM option (included in Enterprise), or
to dual-boot. As far as we can find, nobody had publicly reported Media Composer
running under Wine before this.

Making it work meant **fixing Wine itself**. Media Composer asks Windows for
things Wine did not provide or got wrong, and no setting or workaround could
supply them: without the Wine patches in this repository it does not get past
its splash screen, and without the last of them it starts but is too slow to
respond to be usable. Each fix was found by tracing what Media Composer was
waiting for and then correcting Wine's behaviour to match Windows. Avid's own
software is left exactly as Avid ships it.

**Media Composer First** and **Media Composer Ultimate** were both tested and
work. This repository holds the Wine patches, an installer script that applies
everything, and a full account of each problem and its fix.

This project runs it **directly on Linux**, as a **real, licensed Avid
installation**:

- **It is the official Windows version.** The same Windows installer from
  avid.com that a Windows user downloads, installed with Avid's own MSI package.
  There is no Linux port, no repackaged build and no cracked copy.
- **Avid is not modified at all.** No Avid file is changed: not
  `AvidMediaComposer.exe`, not any of its DLLs, not Avid Link, not PACE. Two
  optional network-output plugins are moved to another folder (not deleted, not
  edited), and Avid's own account tool is run a second time. That is everything
  that happens inside Avid's installation.
- **Licensing is real and untouched.** You sign in to Avid Link with your own
  Avid account and activate your own licence, exactly as on Windows. PACE/iLok
  activation and protection run as Avid designed them. Nothing here bypasses,
  disables or patches the copy protection.
- **Every fix is in Wine or in the Wine prefix.** Media Composer did not run
  because Wine was missing things Windows has. Those gaps are fixed in a
  private Wine build, which leaves the system's Wine alone.

This repository contains **no Avid software**. You need your own Media Composer
installer from avid.com, an Avid account and, for the paid editions, a licence.

## Status

Tested on **Fedora 45 (x86_64, KDE Plasma on Wayland)** with Fedora's
Wine 11.21 (Staging), DXVK, and **Media Composer 2026.8** (26.8.0.58987).

Fedora 45 now ships Wine 11.23. The patches apply to it, and ready-made
files for it are published under
[Releases](https://github.com/ezjones/avid-media-composer-linux/releases), but
Media Composer has not yet been run on 11.23.

| Edition | Licence | Result |
|---|---|---|
| Media Composer First | free, activated through Avid Link | ✅ works |
| Media Composer Ultimate, with the Symphony option | paid, activated through Avid Link | ✅ works |

Both editions are the same installed program; the licence activated in Avid
Link decides which one starts. Standard Media Composer (the edition between the
two) uses the same program and licensing and is expected to work, but was not
tested.

### What works

| Area | Status |
|---|---|
| Installation, Avid Link sign-in, iLok/PACE activation | ✅ |
| Projects and bins | ✅ |
| Playback of video with audio | ✅ |
| Editing on the timeline, responsive interface | ✅ |
| Linking media with AMA | ✅ |
| Transcoding, including AMA-linked media | ✅ |
| Consolidating media | ✅ |
| Video effects and transitions | ✅ |
| Real-time effects playback | ✅ |
| Rendering effects | ✅ |
| Audio effects, including real-time audio effects | ✅ |
| Color correction | ✅ |
| Symphony option (Ultimate) | ✅ |
| ScriptSync and phonetic search | ✅ (the embedded search service must be started first; the launcher does it) |

What has not been tested is listed under [Known limits](#known-limits).

## What was required

Six problems stood between Avid's installer and a Media Composer you can work
in. None of them was the copy protection, and none needed a change to Avid.
Each is explained in full, with how it was found, in
[docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

| # | Symptom | Cause | Fix | Where |
|---|---|---|---|---|
| 1 | `CWinAdminCredential: #UM003: 1008` at startup | Avid signs in as a hidden local helper account that its installer creates. Wine has one user and no account database | Wine treats created accounts as other names for its one user, and signing in returns a real token. Avid's own `CreateUser.exe` then works | Wine: `netapi32`, `advapi32` |
| 2 | `EssentialResourceNotAvailableError`, then quit | Avid picks SRT (video over network) as an output, and SRT fails to start under Wine | the SRT and NDI output plugins are moved to another folder | Avid's plugin folder |
| 3 | splash stuck at `AMPIPluginDSM.avx` (a hidden "AAE.dll could not be loaded") | Wine lacks 5 Windows functions the audio engine calls | the functions are added | Wine: `kernel32`, `powrprof` |
| 4 | "AAXHost.dll could not be loaded" | the Visual C++ 2022 installer leaves Wine's own C++ runtime in place, which lacks functions Avid uses | Microsoft's runtime DLLs are installed directly | Wine prefix |
| 5 | splash stuck at "Volume Manager", one core at 100% | Wine answers "no network" when asked to list network drives, and Avid retries forever | Wine returns an empty list, as Windows does | Wine: `mpr` |
| 6 | clicks and keys appear about 2 seconds late, or only after the next keypress | Wine's X11 driver copies each Direct3D frame into the window before the graphics driver has delivered it, so the screen stays one frame behind | the driver copies again when the frame arrives | Wine: `winex11` (and `winmm`, a timer-thread fix found on the way) |

So the complete list of changes is:

| What | Changed? |
|---|---|
| Avid's program files (`AvidMediaComposer.exe`, DLLs, Avid Link, PACE) | **no** |
| Avid's licensing and copy protection | **no** |
| Avid's plugin folder | two plugin files moved to `Program Files/Avid/disabled-plugins` |
| The system's Wine | **no** |
| A private copy of Wine (`~/.local/opt/wine-avid`) | seven files rebuilt from Wine's source with the patches in `patches/wine/` |
| The Wine prefix | Microsoft's C++ runtime, drive letters, the account Avid's own tool creates |

## Install

```sh
git clone https://github.com/ezjones/avid-media-composer-linux.git && cd avid-media-composer-linux
./install.sh ~/Downloads/Media_Composer_<version>_Win.zip
```

`install.sh` is the one script that does everything. It runs these steps, which
can also be run one at a time and are safe to run again:

| Script | Does | Needs |
|---|---|---|
| `scripts/00-install-deps.sh` | Fedora packages (Wine, DXVK, winetricks, unpacking tools) | sudo |
| `scripts/10-get-wine.sh` | private Wine in `~/.local/opt/wine-avid`: a copy of Fedora's Wine with the 7 files that `patches/wine/*` changes swapped in. They are downloaded ready-made for your exact Wine version (built from `patches/wine/` by this repository's CI, see [Releases](https://github.com/ezjones/avid-media-composer-linux/releases)); if none exist for it, they are built here. The system Wine is not modified | a few MB of download; a local build needs sudo for the build packages, about 10 min and about 3 GB |
| `scripts/20-create-prefix.sh` | prefix `~/.local/share/wineprefixes/avid-mc`, Windows 11 mode, fonts, VC++ runtimes, Microsoft's C++ DLLs, `D:` = `~/AvidMedia` | internet (Microsoft downloads) |
| `scripts/30-install-avid.sh ZIP` | Avid's installers, unmodified: Media Composer MSI, PACE License Support, Avid Link | about 15 GB |
| `scripts/40-apply-avid-fixes.sh` | SRT/NDI plugins moved aside, `Z:` drive removed, Avid's helper account created with Avid's own `CreateUser.exe` | |
| `scripts/50-install-launcher.sh` | `~/.local/bin/avid-media-composer`, a menu entry and a desktop shortcut with Avid's icon (taken from your installed copy) | |
| `scripts/60-verify.sh` | checks that every fix is in place, including that no Avid file is modified. Changes nothing | |

Paths can be changed with `WINE_AVID_ROOT`, `AVID_PREFIX`, `AVID_MEDIA_DIR` and
`AVID_WORK_DIR` (see `scripts/lib.sh`). To build the Wine files from source
instead of downloading them, run with `AVID_BUILD_WINE=1`.

The scripts are written for Fedora. On another distribution the package names
in `scripts/lib.sh` and the way step 10 gets Wine and its source need adapting; the patches
and steps 20 to 60 do not depend on Fedora.

## First start and licensing

1. Start **Avid Link** from the application menu (Wine → Programs → Avid) and
   sign in with your Avid account. It starts in the tray; start it a second
   time if no window opens.
2. Activate your licence in Avid Link, the same way as on Windows. Media
   Composer First needs only the free account; Ultimate uses the licence on
   your account.
3. Start **Avid Media Composer** from the menu or the desktop, or run
   `avid-media-composer`. The first start takes a minute or two.
4. Keep media on `D:`, which is `~/AvidMedia` on the Linux side.

## Checking and maintenance

- **Is everything in place?** Run `scripts/60-verify.sh`. It lists each fix and
  says which one is missing.
- **Avid update:** a new version may put the SRT/NDI plugins back and may
  replace the helper account's login. Rerun `scripts/40-apply-avid-fixes.sh`.
- **Fedora Wine update:** the private Wine is a frozen copy and is not touched
  by dnf. To move to a newer Wine, rerun `scripts/10-get-wine.sh`. A weekly CI
  run publishes files for each new Fedora Wine; until it has, the script builds
  them here. The patches were made for Wine 11.21 and are refreshed for the
  Wine Fedora ships (now 11.23); a later version may need them refreshed again. On the first start after moving to a
  newer Wine, Wine updates the prefix and may offer to install "Wine Mono"
  (its .NET replacement). Either answer is fine: Media Composer starts with or
  without it.
- **Undo:** delete `~/.local/opt/wine-avid`, `~/.local/share/wineprefixes/avid-mc`,
  `~/.cache/avid-media-composer-linux`, `~/.local/bin/avid-media-composer`,
  `~/.local/share/applications/avid-media-composer.desktop` and the
  `avid-media-composer.png` icons under `~/.local/share/icons/hicolor`.

## Known limits

- Tested on one machine with the setup above. Avid hardware, shared storage
  and hardware licence dongles are untested; dongles cannot work, because their
  driver is a Windows kernel driver.
- Wine's X11 driver is required (the default; it runs through XWayland on a
  Wayland desktop). Media Composer crashes with Wine's Wayland driver and with
  Wine's own Direct3D, so DXVK is required too.
- With Media Composer First the splash says `License Type: None`, and First
  still runs.
- ScriptSync and phonetic search need Avid's embedded search service
  (`AvidSearchDB`) running **before** Media Composer starts: under Wine Media
  Composer does not start it, and the phonetic indexer then logs `Indexing
  Database is not running` and never retries. The launcher starts the service
  and waits for its port: about 25 seconds, on the first start after a login.
  The service keeps running after Media Composer quits. Start the launcher
  with `AVID_SEARCH_SERVICE=0` to skip it.
- Not yet tested: the full range of export formats, Titler+, AMA linking of
  every camera format, third-party AVX plugins, long editing sessions.
- `MediaEngineService` (Interplay media engine) does not load: its OpenSSL DLLs
  are missing from Avid's package. That has no visible effect so far.
- The local Wine build was run from scratch in its final form, and the checks
  in step 60 pass on the test machine. Downloading the ready-made Wine files
  (step 10's default) has been checked in CI, not yet on the test machine.
  Steps 20 to 50 were run when the setup was first made and changed slightly
  since. A single `install.sh` run from start to finish on a fresh Fedora
  installation is still to be done.

## Pro Tools too

Building on the findings here, [@djimc](https://github.com/djimc) got **Avid
Pro Tools** running under Wine as well, and shared their script and patches in
[issue #4](https://github.com/ezjones/avid-media-composer-linux/issues/4).
Tested on Debian Trixie with Pro Tools 24.10 and Wine 12.0-rc1 (Staging): Pro
Tools starts, opens a session and plays, without needing wineasio. Their setup
is separate from this repository: it makes its own prefix and frozen Wine
build, and its patches are made against Wine 12.0-rc1. See the issue for the
files and details.

## Repository layout

```
install.sh                     the one script: runs every step
scripts/                       the steps; lib.sh holds shared settings
scripts/60-verify.sh           read-only check of every fix
scripts/tools/                 build-wine-files.sh (builds the patched Wine files),
                               wnettest.c (checks Wine's network-drive answer)
patches/wine/                  the eight Wine patches (made for Wine 11.21, refreshed for 11.23)
.github/workflows/             CI that builds and publishes the patched Wine files
docs/HOW-IT-WORKS.md           every problem: symptom, diagnosis, cause, fix
docs/DIAGNOSTICS.md            how the problems were found, for the next one
docs/NEXT-STEPS.md             ideas for further work
docs/images/                   pictures for this README
```

## Licences

The scripts and documentation are under the [MIT licence](LICENSE). The Wine
patches in `patches/wine/` are derived from Wine and stay under Wine's licence
(LGPL 2.1 or later), as do the Wine files built from them and published under
Releases.
Avid, Media Composer, Avid Link, PACE and iLok are trademarks of their owners;
this project is not affiliated with them.
