# How Avid Media Composer was made to run under Wine

This is the full record of every problem between "download the installer" and
"Media Composer plays and transcodes video with audio", in the order they were
hit. Each section has the symptom, how it was diagnosed, the cause, and the fix.

Tested with **Media Composer 2026.8 (26.8.0.58987)**, run as Media Composer
First and, with a paid licence activated in Avid Link, as Media Composer
Ultimate; Avid Link 26.4,
PACE License Support 5.10.4, on **Fedora 45 (x86_64)** with Fedora's
**Wine 11.21 (Staging)** and DXVK.

**What was never touched:** the PACE/iLok copy protection. Every fix below is
either a gap in Wine (fixed in Wine), a broken runtime install (fixed by
installing Microsoft's real files), or a configuration choice. No Avid file is
modified.

---

## 0. Installation

**What happens:** the installer zip is an InstallShield wrapper (`setup.exe`)
around a normal Windows Installer package plus prerequisites:

```
MediaComposer/Installers/MediaComposer/
  setup.exe, Setup.ini (UTF-16)            InstallShield launcher
  Avid Media Composer.msi                  the actual program (MSI, files uncompressed beside it)
  ISSetupPrerequisites/
    AvidLink/AvidLinkSetup.exe             sign-in / licensing app (InstallShield)
    PACE License Support 5.10.4/           PACE license service (InstallShield + .iss answer file)
    Sentinel USB 7.6.9 Driver/             hardware dongle kernel driver (skipped)
    Microsoft Visual C++ 2008/2013/2015-2022 Redistributables
```

**Fix:** skip `setup.exe` and install each part directly, so each failure has
one clear cause:

- `msiexec /i "Avid Media Composer.msi" /qn /l*v <log> NOTADDREMOVE=1`
  (the command line Avid's `Setup.ini` uses). Exit code 3010 = success, reboot
  required; Wine reports it as 194 because exit codes are truncated to one byte
  (3010 mod 256 = 194).
- PACE: `"License Support Win64.exe" /s /f1"<the bundled .iss>"`. Its service
  `PaceLicenseDServices` (`LDSvc.exe`) is type `0x10`, an ordinary user-mode
  service, **not** a kernel driver, so it runs under Wine.
- Avid Link: `AvidLinkSetup.exe /s /v"/qn"`.
- Sentinel USB: skipped (kernel driver; only for physical dongles).
- `wineboot -r` afterwards for the requested reboot.

Note for zsh users: quote `'/l*v'`, otherwise zsh treats it as a glob and
silently drops the whole command.

Avid Link then starts (it runs in the tray; start it a second time to open its
window) and **signing in with an Avid account works**.

---

## 1. `CWinAdminCredential: #UM003: 1008`

**Symptom:** first launch shows a dialog
`Exception: std::exception, what:CWinAdminCredential: #UM003: 1008` and stops.

**Diagnosis:**
- The string lives in `CoreUtils.dll`. Its imports give the plot away:
  `AllocateAndInitializeSid`, `CheckTokenMembership`, `OpenThreadToken`,
  `SetThreadToken`, `DuplicateTokenEx`, `LogonUserA`, `RegOpenKeyExA`.
- Disassembling the code that formats `#UM003` shows it is the failure branch of
  `RegOpenKeyExA(HKLM, "Software\Avid Technology\User Mode")`, reading values
  `usermode0..2`. The `1008` (`ERROR_NO_TOKEN`) is just a stale `GetLastError()`
  from an earlier `OpenThreadToken`.
- That key is written at install time by `Utilities\CreateUser\CreateUser.exe`
  ("Avid user enabler for user mode"): it creates a hidden **local Windows
  account** with `NetUserAdd`, looks it up with `LsaLookupNames2`, grants rights
  with `LsaAddAccountRights`, and stores encrypted credentials in that key.
  Media Composer then signs in as that account at startup (`LogonUserA` plus
  thread impersonation) to get privileges such as raised base priority.
- Under Wine, `NetUserAdd` only remembers the account inside the calling
  process, `LsaLookupNames2` then fails with `STATUS_NONE_MAPPED`
  (`c0000073`), and `CreateUser.exe` quietly stops before writing the key.
  Wine has no local account database.
- Launching "as administrator" (ShellExecute verb `runas`) does not help: the
  constructor is called with a flag that skips the real admin check, so Avid
  always takes the helper-account path.

**Fix:** `patches/wine/0006-...patch`, in Wine. Wine already lets the current
Unix user stand in for the one Windows user. The patch extends that: an account
created with `NetUserAdd` is another name for that same user.

| Function | Change |
|---|---|
| `NetUserAdd`, `NetUserDel` (netapi32) | also record or remove the name under `HKLM\Software\Wine\LocalUsers`, so other processes see it |
| `NetUserSetInfo` (netapi32) | was an unimplemented stub; now succeeds for known accounts (password level 1003 is kept for accounts created in the same process) |
| name lookup (`LookupAccountName`, `LsaLookupNames2`; advapi32) | a recorded name resolves to the current user's SID |
| `LogonUserW` (advapi32) | for the current user or a recorded name, returns a real primary token (a copy of the process token) instead of the fake handle `0xdeadbeef`; the password is not checked |

With that, Avid's own `CreateUser.exe -replace` completes (account, rights,
password, the `User Mode` key, registry permissions), and at startup
`CoreUtils.dll` signs in with `LogonUserA(name, ".", password,
LOGON32_LOGON_BATCH)` on each of its threads and impersonates the token.
`40-apply-avid-fixes.sh` runs `CreateUser.exe -replace` and checks that the key
exists. **No Avid file is modified.**

*History:* until this patch existed, the scripts offered an opt-in 3-byte change
to `CoreUtils.dll` (the function that checks Administrators membership, RVA
`0x159c` in build 26.8.0.58987, made to return "yes"). It is no longer used,
and `40-apply-avid-fixes.sh` puts the original file back if it finds that change.

---

## 2. `EssentialResourceNotAvailableError` (Quit only)

**Symptom:** after section 1, a dialog `EssentialResourceNotAvailableError`
with a single **Quit** button.

**Diagnosis:** `Avid FatalErrorReports\AVID_VDM_log__00.txt` shows Open I/O
enumerating three output plugins (HWSDK_Manifold, NDI, SRT), selecting
`OpenIO_SRT_Family`, which fails with `8000ffff`, then
`kHWCerr_EssentialResourceNotAvailableError: "Failure to connect to attached hardware."`

**Fix:** move `AVX2_Plug-Ins\OpenIO_SRT.acf` and `OpenIO_NDI.acf` out of the
plugin folder (both are network video outputs, not needed for local editing).
Without them Avid uses no external output, as on a normal desktop.

---

## 3. Splash stuck at `Initializing plugin: AMPIPluginDSM.avx`

**Symptom:** the Media Composer First splash appears and never moves past the
audio engine plugin. Several threads report the loader lock timing out.

**What it was *not*:** it looked like the PACE protection hanging on Wine (it
unpacks a protection module into `%TEMP%\wwf*.tmp`, raises single-step
exceptions, opens `\\.\PhysicalDrive0` and `\pipe\lrpc\lsasspirpc`). Attaching
a debugger makes the process exit, so debuggers are useless here.

**Diagnosis that worked:** `WINEDEBUG=+msgbox` revealed a message box hidden
*behind* the splash:

```
AAE.dll could not be loaded. Please contact the software publisher ...
Error details: Could not find imported function in specified DLL.
```

`WINEDEBUG=warn+module` then shows the failed lookups right before it:

```
LdrGetProcedureAddress "PowerWriteFriendlyName" not found in powrprof.dll
```

The protection wrapper resolves the real imports of `AAE.dll` itself, so the
normal import table only shows a stub list, but the import names are stored as
plain strings in the file. Comparing every name in that block against Wine's
exports gives the complete list of gaps for `AAE.dll`:

| DLL | Missing in Wine 11.21 |
|---|---|
| `powrprof.dll` | `PowerDuplicateScheme`, `PowerDeleteScheme`, `PowerWriteFriendlyName`, `PowerWriteDCValueIndex` |
| `kernel32.dll` | `GetProcessorSystemCycleTime` |

(plus `kernel32!GetEnabledExtendedFeatures`, which the protection module probes for)

**Fix:** add them to Wine (`patches/wine/0001`, `0002`):
- the four power-plan functions are what Avid uses to create a temporary "high
  performance" power plan; under Wine they succeed without doing anything
  (`PowerDuplicateScheme` hands back the source scheme's GUID);
- `GetProcessorSystemCycleTime` fills one cycle counter per active processor
  (from the performance counter) with the documented buffer-size semantics;
- `GetEnabledExtendedFeatures` forwards to `ntdll.RtlGetEnabledExtendedFeatures`.

`kernel32.dll` cannot be replaced from the application folder (Wine always uses
its own), which is why these fixes live in a private Wine build rather than in
a DLL next to Avid. A drop-in `powrprof.dll` beside `AvidMediaComposer.exe` does
work for the power functions (Avid looks in its own folder first) and was the
first proof that this was the right track.

---

## 4. `AAXHost.dll could not be loaded`

**Symptom:** with section 3 fixed, the same kind of message box for the next
protected DLL, `AAXHost.dll` (the AAX plugin host).

**Diagnosis:** no failed lookup is logged this time. The last module loaded
before the box is `MSVCP140.dll`, and the loader trace says **`builtin`**, even
though winetricks `vcrun2022` was installed and the override says
`native,builtin`. The file in `system32` turned out to be Wine's own copy:
Microsoft's installer saw Wine's builtin claiming a newer version and skipped
it. Three DLLs were affected: `msvcp140`, `msvcp140_2`, `vcruntime140_1`.
Wine's `msvcp140` lacks C++ library exports that `AAXHost.dll` imports.

**Fix:** extract Microsoft's DLLs from the `vc_redist.x64.exe` that winetricks
downloaded (`cabextract` the outer exe, then each inner cab; files are named
`*.dll_amd64`) and copy them into `system32` (`20-create-prefix.sh`).

---

## 5. Splash stuck at `Initializing Avid Media Access Volume Manager`

**Symptom:** past the audio engine, the splash sits at the volume manager. The
main thread uses ~100% CPU and holds a lock another thread is waiting on.

**Ruled out along the way:** Wine's `Z:` drive (the whole Linux filesystem)
being scanned; `D:` mapped to a Linux folder; volume device opens of `\\.\C:`
(given placeholder `c::`/`d::` entries); slow first-launch cache building (a
10-minute run changed nothing); the audio path (Avid's DirectSound requests
`IDirectSoundNotify` on the primary buffer, which Windows also refuses, and its
buffers and Wine's mixer run normally).

**Diagnosis that worked:** `perf record -p <pid>` (sampling from outside, no
debugger) on the busy thread: 97% of samples in a 70-byte loop of AVX2
`vmovdqa` stores, i.e. `memset` in Microsoft's `vcruntime140.dll`, called from
Avid's `AvCoreM2W10.dll`. Disassembling the caller shows a network enumeration:

```
WNetOpenEnumW(RESOURCE_CONNECTED, 0, 0, NULL, &h)     ; return value ignored
loop:
  memset(buf, 0, 0x4000)
  r = WNetEnumResourceW(h, &count = -1, buf, &size)
  if r == ERROR_NO_MORE_ITEMS -> done
  ... otherwise try again
```

`WINEDEBUG=+mpr` confirmed it, 40 million calls in 90 seconds:

```
WNetOpenEnumW (00000001, ...) Returning 1222      ; ERROR_NO_NETWORK, no handle
WNetEnumResourceW (0000000000000000, ...) Returning 487   ; ERROR_INVALID_ADDRESS
WNetEnumResourceW (0000000000000000, ...) Returning 487
...
```

Wine has no network providers configured, so it refuses to even open an
enumeration. Windows always has at least the "Microsoft Windows Network"
provider, so there the call succeeds and ends with `ERROR_NO_MORE_ITEMS` (259).
Avid only leaves the loop on 259.

**Fix (`patches/wine/0003`):** with no providers, `WNetOpenEnumW`/`A` for
`RESOURCE_CONNECTED` return a valid, empty enumerator, and enumerating it
returns `WN_NO_MORE_ENTRIES` with a count of 0: the same answer Windows gives on
a machine with no mapped network drives. `scripts/tools/wnettest.c` is a
10-line check:

```
before: WNetOpenEnumW -> 1222 handle 0     WNetEnumResourceW -> 487
after:  WNetOpenEnumW -> 0    handle ...   WNetEnumResourceW -> 259 count 0
```

After this Media Composer opens, plays video with audio, and transcodes.

---

## 6. The interface reacts about 2 seconds late

**Symptom:** Media Composer runs, but a click on a timeline clip or a button
shows about 2 seconds later, and some buttons seem to need two clicks. Track
keys look mixed up: press 9 then 0 quickly and A1 changes when 0 is pressed,
A2 a few seconds after that. Each new keypress makes the *previous* change
appear at once; moving the mouse does not.

**Ruled out along the way:** input delivery (keys and clicks reach Avid within
about 1 ms, in the right window, with correct modifier and button state); CPU
load and power profile; DXVK's vsync and frame queue (`dxgi.syncInterval = 0`,
`dxgi.maxFrameLatency = 1` changed nothing); a wait with a 2-second timeout
(the main thread is idle during the delay). Wine's Wayland driver and Wine's
own Direct3D (wined3d) could not be used for comparison: Avid crashes with both.

**Cause:** the screen is one frame behind. Avid's interface is Qt 6 drawing
with Direct3D 11, which DXVK turns into Vulkan swapchains. Those windows are
child windows, or toplevels with child windows, and for these Wine's X11
driver renders into a hidden X window and copies the result into the visible
toplevel window right after `vkQueuePresentKHR` returns
(`X11DRV_client_surface_present` in `dlls/winex11.drv/init.c`, called from
`win32u_vkQueuePresentKHR`). Mesa's X11 swapchain presents from its own thread
on its own X connection, so when `vkQueuePresentKHR` returns the frame has
usually not reached the hidden window yet, and the copy picks up the previous
frame. A program that redraws all the time hides this (it is only ever one
frame late). Avid redraws on demand, so the new frame stays invisible until
something else causes a redraw: the next keypress, or a periodic repaint a
second or two later.

A trace (`WINEDEBUG=+x11drv`) shows the order directly: the copy, and 1 to 2 ms
later the damage event for the frame arriving.

**Fix:** `patches/wine/0005-...patch`. The driver creates an XDamage object for
each hidden client window, on the X connection of the thread that owns the
toplevel window. When a frame really arrives, the X server sends a damage
event, and the handler copies the window again. The immediate copy is kept.
`libXdamage.so.1` is loaded at run time; without it the driver behaves as
before. `WINE_X11_NO_PRESENT_DAMAGE=1` turns the fix off for comparison.

This is the only fix on the Unix side of Wine: `scripts/tools/build-wine-files.sh`
rebuilds `winex11.so` and therefore configures the build with X, OpenGL and
Vulkan, so the rebuilt driver has the same features as Fedora's. It is built
in a container of the same Fedora release, against the same libraries, as the
Wine it is installed into.

**Found on the way, `patches/wine/0004-...patch`:** Qt starts and stops a
multimedia timer constantly. Wine's `winmm` ends its timer thread whenever no
timer is left, so each restart created a new thread (about 70 per second, each
with DLL attach and detach notifications for every loaded module). The patch
lets the thread wait 5 seconds for a new timer before it exits. It did not
cause the lag, but removes the churn.

---

## 7. Monitors and menu text go black after a workspace switch

**Symptom:** switch to another workspace and back, and the Composer returns with
the source and record monitors black, or holding a stale, stretched frame.
Menu labels can be missing until the pointer passes over them. Play brings the
monitors back; the next redraw brings the labels back.

**Ruled out:** the compositor (repeated with picom instead of xfwm4: same
result); a missing repaint request (`xrefresh` repaints the interface and the
timeline, but not the monitors); a stale window size (resizing by one pixel
changes nothing); the frame-late fix of section 6 (the frame is not late, it is
gone).

**Cause:** the window manager unmaps a window that leaves the workspace, and an
unmapped X window has no contents to restore — X11 has no equivalent of
Windows' Desktop Window Manager copy. The compositor frees its own pixmap on
unmap as well. Avid draws on demand, so the lost frame is not drawn again: the
copy into the window only happens on the next `Direct3D/Vulkan` present, which
is why one play (a new present) restores a monitor, and why hovering restores
a label (it forces a redraw of that item).

**Fix:** `patches/wine/0007-...patch`. On `Expose` the driver copies the last
frame of each client surface of that window into it again
(`X11DRV_present_client_surfaces`). Those copies use the same source DC as a
present, so the patch also re-points that DC when the client window was
resized — which Avid does when it re-lays out its monitors after the window is
mapped again — otherwise the copy reads a buffer with the old geometry and the
monitors show diagonal stripes.

The same thing happened when a window was covered and uncovered, or minimized
and restored, so the fix is not specific to workspaces. `WINEDEBUG=+x11drv`
logs `presenting N client surface(s) of window ... again` when it acts;
`docs/DIAGNOSTICS.md` has the shorter write-up used while diagnosing it.

---

## 8. ScriptSync and phonetic search: the embedded search service must be running

**Symptom:** ScriptSync fails with `Exception std::exception, what:Failed to
create transform rule`, and `AvidPhoneticIndexer_log.txt` repeats `Indexing for
mob "<clip>" failed` with `Error: Indexing Database is not running` for every
clip.

**Ruled out:** ICU and the machine-learning side. The message comes from
`avidml.dll` next to ICU messages, but with the database running the same
transcription indexes at 23 to 28 times realtime on the CPU, with no model or
`cudnn` involved.

**Cause:** ScriptSync searches an embedded Elasticsearch 8.19 (the `Search/`
folder inside Media Composer, with its own JDK, on port 9281, TLS and a local
user). It is installed as the Windows service `AvidSearchDB`. Under Wine Media
Composer never starts that service: it stays `STOPPED` with exit code 1077
("the service has not been started"), and the phonetic indexer marks the
database unavailable and does not check again for as long as it runs.

**Fix:** start the service and wait for its port **before** Media Composer
starts:

```
wine sc start AvidSearchDB      # in the prefix, in the background: `sc start` can hang
until ss -tln | grep -q ':9281 '; do sleep 2; done   # about 25 seconds
```

The launcher does this (step 50), and only when there is something to wait
for:

- It asks `sc query AvidSearchDB` first. A running service is left alone; an
  installation without the service prints no `STATE` line and Media Composer
  starts at once.
- After a failed start (the service is `STOPPED` again once `sc start` has
  returned) it stops waiting, instead of sitting out the full minute.
- `AVID_SEARCH_SERVICE=0` in the environment skips the service altogether, for
  people who do not use ScriptSync or phonetic search.

The service survives Media Composer exiting, so the wait of about 25 seconds
happens once, on the first start after a login or a `wineserver -k`, not on
every start. The other side of that: Elasticsearch and its JVM keep running
after Media Composer quits. `wine sc stop AvidSearchDB` (or `wineserver -k`)
in the prefix stops them. A Media Composer that was already open keeps the
stale "database not running" state, so the order matters: service first, then
Media Composer.

---

## Things that turned out not to matter

- `WINE_HIDE_WINE_VERSION=1`: no effect.
- Running elevated (`runas` via a VBScript `ShellExecute`): no effect, see section 1.
- Newer PACE License Support (6.x) or alternative Wine builds: not needed.
- Missing `LIBEAY32.dll`/`SSLEAY32.dll` for `libavid-cppacs.dll` (Interplay media
  engine) and `cudnn64_9.dll` for the Python transcription module: logged at
  startup, not fatal. Transcription runs on the CPU without `cudnn` (indexing
  measured at 23 to 28 times realtime).
- A false alarm worth knowing: Fedora 45's `wine-pulseaudio` ships only
  `winepulse.so`, no `winepulse.drv`. That is correct for current Wine, where
  `mmdevapi` loads the Unix driver directly. Sound works.

## Licensing notes

- This repository contains no Avid software. You need your own installer and
  Avid account; Media Composer First is activated through Avid Link as normal.
- Avid only licenses Media Composer in virtual machines with a VM option
  (included in Enterprise). Wine is not a virtual machine; the program runs
  directly on your hardware.
- The splash shows `License Type: None`; Media Composer First still runs. This
  has not been investigated further.
