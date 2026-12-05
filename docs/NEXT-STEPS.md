# Next steps

## 1. Replace the CoreUtils.dll workaround with a Wine fix

**Goal:** Media Composer starts with an **unmodified** `CoreUtils.dll`, so no Avid
file is changed at all. The `--patch-coreutils` step and
`scripts/tools/patch_coreutils.py` can then be retired.

### Background

At install time Avid's `CreateUser.exe` creates a hidden local Windows account
and stores its encrypted login in `HKLM\Software\Avid Technology\User Mode`
(`usermode0..2`). At startup `CoreUtils.dll` (`CWinAdminCredential`) reads that
key, signs in as the account (`LogonUserA`), duplicates the token and
impersonates it to gain privileges such as raised base priority. Details:
[HOW-IT-WORKS, section 1](HOW-IT-WORKS.md#1-cwinadmincredential-um003-1008).

What Wine 11.21 does at each step:

| Step | Caller | API | Wine 11.21 |
|---|---|---|---|
| create account | CreateUser.exe | `NetUserAdd` | remembered in memory, in the calling process only |
| look it up | CreateUser.exe | `LsaLookupNames2` | unknown name: `STATUS_NONE_MAPPED` (`c0000073`); CreateUser stops here |
| set password | CreateUser.exe | `NetUserSetInfo` | `@ stub` in the spec: calling it would raise an unimplemented-function error |
| grant rights | CreateUser.exe | `LsaAddAccountRights` | stub returning success (fine) |
| store login | CreateUser.exe | registry | works once reached |
| sign in | CoreUtils.dll | `LogonUserA` | non-service logons return a fake handle `0xdeadbeef` |
| use token | CoreUtils.dll | `DuplicateTokenEx`, `SetThreadToken`, `AdjustTokenPrivileges` | work, given a real token |

### Approach: account aliases instead of a real user database

Wine already models a single Windows user ("let the current Unix user id
masquerade as first Windows user account", `dlls/advapi32/security.c`). Extend
that model: every account created with `NetUserAdd` is an **alias** of that one
user. No password database, no new token types.

| Component | File | Change |
|---|---|---|
| `NetUserAdd` / `NetUserDel` | `dlls/netapi32/netapi32.c` | also record or remove the name under a Wine registry key (for example `HKLM\Software\Wine\LocalUserAliases\<name>`) so other processes see it |
| `NetUserSetInfo` | `dlls/netapi32/netapi32.c`, `netapi32.spec` | implement: accept levels Avid uses (password change), return `NERR_Success` for registered aliases and the current user |
| name lookup | `dlls/advapi32/security.c` (`lookup_local_user_name`) | if the account is a registered alias, answer like for the current user (`lookup_user_account_name`), i.e. return the current user's SID |
| `LogonUserW` | `dlls/advapi32/advapi.c` | for the current user or a registered alias (interactive, batch, network logon types): return a real token, a primary duplicate of the caller's process token, instead of `0xdeadbeef` |

Estimated 60 to 100 lines. Delivered as `patches/wine/0004-...patch`, built by
`scripts/10-build-wine.sh` like the others (`netapi32.dll` and `advapi32.dll`
added to the list of rebuilt DLLs).

### Test plan

1. Fresh copy of a clean prefix (Avid installed, original `CoreUtils.dll`, SRT
   and NDI plugins moved aside, Microsoft's C++ runtime in place).
2. Rerun `CreateUser.exe -replace` from `Program Files\Avid\Utilities\CreateUser`
   with `WINEDEBUG=+relay` limited to netapi32/advapi32 LSA calls; expect
   `NetUserAdd`, `LsaLookupNames2`, `NetUserSetInfo`, `LsaAddAccountRights` to
   succeed and the `User Mode` key to appear.
3. Small mingw test program: `NetUserAdd` then, from a *separate* process,
   `LookupAccountNameW` and `LogonUserW` for that name; check a usable token
   comes back (`GetTokenInformation(TokenUser)` returns the current user's SID,
   `SetThreadToken` succeeds).
4. Start Media Composer with the original `CoreUtils.dll`: no `#UM003`, splash
   proceeds as with the workaround; then repeat the "What works" checks from
   the README (playback, editing, transcode, consolidate, effects, rendering,
   audio effects, color correction).
5. Also check registry permissions: CreateUser sets ACLs on
   `HKLM\Software\Avid Technology` for the account; with the alias SID being
   the current user's, access must still work.

### Done when

- Media Composer runs with the unmodified `CoreUtils.dll` (same SHA-256 as installed).
- `scripts/30-install-avid.sh` runs `CreateUser.exe -replace` again after
  install (Wine reports the MSI custom action as successful even when it did
  nothing), and `40-apply-avid-fixes.sh` no longer offers `--patch-coreutils`.
- README and HOW-IT-WORKS updated: "no Avid file is modified".

## 2. Other ideas

- Send the Wine fixes (kernel32, powrprof, mpr, winmm, winex11) to WineHQ, so future
  Wine versions run Media Composer without a private build.
- Test Media Composer and Media Composer Ultimate with a paid licence.
- Test the untested areas listed in the README (export formats, Titler+, AMA,
  third-party AVX plugins, long sessions).
- Run `install.sh` end to end on a fresh Fedora installation.
