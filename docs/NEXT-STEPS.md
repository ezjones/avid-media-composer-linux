# Next steps

## Ideas

- Send the Wine fixes (kernel32, powrprof, mpr, winmm, winex11, netapi32/advapi32) to WineHQ, so future
  Wine versions run Media Composer without a private build.
- Test standard Media Composer (First and Ultimate are tested), and repeat the
  README's "What works" list in detail under an Ultimate licence.
- Test the untested areas listed in the README (export formats, Titler+, AMA,
  third-party AVX plugins, long sessions).
- Run `install.sh` end to end on a fresh Fedora installation. The scripts were
  changed by hand-tested steps since the last full run (X11 driver build,
  helper-account step).
