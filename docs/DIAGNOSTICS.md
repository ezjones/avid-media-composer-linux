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
