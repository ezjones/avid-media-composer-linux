#!/usr/bin/env python3
"""Patch Avid's CoreUtils.dll so its admin-credential check reports
"impersonation not needed" (the path Avid already uses for genuine admins).

Only applies to a known build: the file's SHA-256 and the original bytes are
checked first, and nothing is written unless both match. A backup is kept as
CoreUtils.dll.orig. Restore by copying it back.

Media Composer 2026.8 (26.8.0.58987), CoreUtils.dll:
  function at RVA 0x159c (file offset 0x99c), which builds the BUILTIN\\Administrators
  SID (AllocateAndInitializeSid 32/544) and calls CheckTokenMembership.
  original: 48 89 5c 24 20   (mov [rsp+20h], rbx -- function prologue)
  patched : b0 01 c3         (mov al, 1 ; ret   -> "is a genuine admin")
"""
import hashlib, shutil, struct, sys, os

KNOWN = {
    # sha256 of the original file : (rva of the check, expected original bytes)
    "72fc1d04b5655549b3ab5fd6d0cad42bdeee18490beaba44e5bf46358351c9fe": (0x159c, bytes.fromhex("48895c2420")),
}
PATCHED_SHA = "458e3f0934a79624983796749ef6bc767d17070e4af9775bd8ff01a9255aeb81"
NEW = bytes.fromhex("b001c3")

def rva_to_offset(data, rva):
    pe = struct.unpack_from("<I", data, 0x3c)[0]
    nsec = struct.unpack_from("<H", data, pe + 6)[0]
    opt = struct.unpack_from("<H", data, pe + 20)[0]
    o = pe + 24 + opt
    for _ in range(nsec):
        vs, va, rs, ra = struct.unpack_from("<IIII", data, o + 8)
        if va <= rva < va + max(vs, rs):
            return rva - va + ra
        o += 40
    raise ValueError("RVA not in any section")

def main(path):
    data = bytearray(open(path, "rb").read())
    sha = hashlib.sha256(data).hexdigest()
    if sha == PATCHED_SHA:
        print(" ok CoreUtils.dll already patched"); return 0
    if sha not in KNOWN:
        print("err unknown CoreUtils.dll (sha256 %s)." % sha, file=sys.stderr)
        print("    Different Media Composer version: see docs/HOW-IT-WORKS.md, section 1,", file=sys.stderr)
        print("    for how to find the same function in another build.", file=sys.stderr)
        return 1
    rva, orig = KNOWN[sha]
    off = rva_to_offset(data, rva)
    if bytes(data[off:off + len(orig)]) != orig:
        print("err bytes at 0x%x do not match, not patching" % off, file=sys.stderr); return 1
    backup = path + ".orig"
    if not os.path.exists(backup):
        shutil.copy2(path, backup)
    data[off:off + len(NEW)] = NEW
    open(path, "wb").write(data)
    print(" ok patched CoreUtils.dll at file offset 0x%x (backup: %s)" % (off, os.path.basename(backup)))
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
