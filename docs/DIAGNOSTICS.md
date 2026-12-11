# Diagnosing problems

Techniques that worked on this project, roughly in the order to try them.
All of them observe from the outside; none of them modify Avid.

## Avid's own logs

```
C:\users\Public\Documents\Avid Media Composer\Avid FatalErrorReports\
  EVENTLOG.LOG, APPEVENT.LOG       startup stages, fatal exceptions
  AVID_VDM_log__00.txt             video device / Open I/O selection
C:\ProgramData\Avid\Support\Logs\  Avid Link
```

A `Startup` line followed by a `Hardware` line means initialization got past
licensing and device setup.

## Message boxes hidden behind the splash

The splash window covers dialogs. Always run once with:

```
WINEDEBUG=err+all,fixme-all,+msgbox
```

and look for `MSGBOX_OnInit`: it prints the full dialog text.

## Missing functions

```
WINEDEBUG=err+all,fixme-all,+loaddll,warn+module
```

- `LdrGetProcedureAddress "X" not found in Y.dll`: Wine lacks export X.
  The `Java_*`/`JNI_OnLoad` misses come from Avid's bundled Java and are normal.
- `No implementation for MSVCP140.dll.?...`: a builtin runtime is being used
  where Microsoft's is needed.
- `Loaded L"...\X.dll" ... : builtin` vs `native` tells you whose DLL is in use.

PACE-protected DLLs resolve imports themselves, so a missing import may not be
logged. Their import names are still plain strings in the file: extract the
block around the system DLL names (`KERNEL32.dll`, `POWRPROF.dll`, ...) and
compare against the export tables of the DLLs in Wine's `x86_64-windows`
folder and the prefix's `system32`.

## Hangs and busy loops

1. Check CPU: `ps -o pcpu,etimes -p <pid>`; per thread:
   `awk '{print $14}' /proc/<pid>/task/*/stat`.
2. `loader_section ... wait timed out ... blocked by <tid>` in Wine's output tells
   you which thread holds the lock.
3. **Do not attach a debugger** (`winedbg`, `gdb`): the copy protection reacts
   and the process exits.
4. Sample instead: `perf record -e cpu-clock -F 999 -g -p <pid> -- sleep 20`,
   then `perf report --tid <tid> --sort sym`. PE code shows up as `[JIT]`
   addresses: map them to modules with `/proc/<pid>/maps` and the load addresses
   from a `+loaddll` run (system DLL addresses are stable between runs).
5. Disassemble the hot spot with `x86_64-w64-mingw32-objdump -d -M intel
   --start-address=... --stop-address=...` and follow `jmp [rip+...]` thunks to
   the import table (`objdump -p`) to see which API it keeps calling.
6. Confirm with the matching Wine channel (`+mpr`, `+volume`, `+file`,
   `+dsound`, `+mmdevapi`, ...) and, ideally, a 10-line test program built with
   `x86_64-w64-mingw32-gcc` that makes the same calls (see `scripts/tools/wnettest.c`).

Heavy channels (`+file`, `+relay`, `+mpr` during the loop) produce gigabytes in
minutes; use short runs.

## Window detection

Wine's windows do not always appear in `xprop -root _NET_CLIENT_LIST` on a
Wayland desktop (XWayland); the splash itself did not. Ask a human what is on
screen, or rely on `+msgbox`.

## The interface reacts late

When input seems delayed, first find out which side is late: Avid acting on
the input, or the screen showing the result.

- **Is the input late?** `WINEDEBUG=+relay,+key,+timestamp` (large log) shows
  when each key and click reaches Avid's window procedure. Here they arrived
  within about 1 ms.
- **Is Avid busy?** `top -H -p <pid>`: an idle main thread during the delay
  means it is waiting, not working.
- **A telling test:** press two different keys quickly. If the first key's
  result appears when the second key is pressed, the screen is one frame
  behind: each redraw shows the previous frame.
- **Confirm it:** `WINEDEBUG=+x11drv,+timestamp` logs every copy of a
  Direct3D/Vulkan frame into the window (`X11DRV_client_surface_present`) and,
  with the patched driver, every frame arrival (`X11DRV_DamageNotify`). The
  arrival comes 1 to 2 ms after the copy. `WINE_X11_NO_PRESENT_DAMAGE=1` turns
  the fix off, to compare.

Keep an eye on the size of trace logs, and stop the Wine server of the prefix
(`wineserver -k`) after a traced run: it keeps the trace setting, and keeps
logging, for every program started in that prefix until it exits.

## Black monitors and missing menu text after a workspace switch

Switch to another workspace and back, and the Composer can come back with the
record and source monitors black (or holding a stale, stretched frame), and
menu labels invisible until the pointer passes over them. Pressing play brings
the monitors back; the next redraw brings the labels back.

- **The window is unmapped, and the X server drops its contents.** The window
  manager unmaps a window when it leaves the workspace, and an unmapped window
  has no contents to restore when it is mapped again. Windows composites from a
  copy the display server keeps; X11 has no such copy here, and the
  compositor (xfwm4 or picom) frees its own pixmap on unmap as well.
- **Avid draws on demand.** A program that redraws constantly hides this (it is
  only ever one frame late). Avid paints when something changes, so the frame
  that was lost is not drawn again: the copy into the window only happens on
  the next `Direct3D/Vulkan` present (`X11DRV_client_surface_present`), which
  is why play brings a monitor back and hovering brings a label back.
- **Fix:** `patches/wine/0007-...patch`. On `Expose` the driver copies the last
  frame of each client surface of that window into it again
  (`X11DRV_present_client_surfaces`). Those copies go through the same
  `hdc_src` as a present, so the patch also re-points the source DC when the
  client window was resized, as happens when Avid re-lays out its monitors
  after a map; otherwise the copy reads a buffer with the old geometry and the
  monitors show stripes.
- **To compare:** with `WINEDEBUG=+x11drv`, an `Expose` now logs
  `presenting N client surface(s) of window ... again`. Without the patch the
  window stays as the application left it until the next present.

The same thing happens when a window is covered by another window and
uncovered, or minimized and restored, so the fix is not specific to
workspaces.

## Trying a Wine change safely

On btrfs, `cp -a --reflink=auto` makes an instant copy of both the private Wine
and the prefix, so a change can be tried without touching the working setup.
In the copied prefix, point `dosdevices/d:` at an empty folder, and remember
that `drive_c/users/<you>/Documents` is a link to your real Documents folder:
a test copy of Media Composer opens your real projects.
