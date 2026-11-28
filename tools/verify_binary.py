#!/usr/bin/env python3
"""Static sanity checks for a binary built by this toolchain (no device needed).

usage: verify_binary.py <Mach-O file> [armv6,armv7]   (thin or fat; optional list = exactly these slices expected)
Per slice: header, load-command layout, code-signature structure and every page hash.
"""
import hashlib, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import ios4ld


def check_slice(name, d):
    ok = True
    magic, cpu, sub, ftype, ncmds, szcmds, flags = struct.unpack("<IiiIIII", d[:28])
    off = 28
    sig = None
    segs = []
    for _ in range(ncmds):
        cmd, size = struct.unpack("<II", d[off:off + 8])
        if cmd == ios4ld.LC_CODE_SIGNATURE:
            sig = struct.unpack("<II", d[off + 8:off + 16])
        if cmd == ios4ld.LC_SEGMENT:
            segs.append((ios4ld.cstr(d[off + 8:off + 24]),) + struct.unpack("<IIII", d[off + 24:off + 40]))
        off += size
    print("%s: magic %08x cpu %d subtype %d filetype %d flags %#x, %d load commands" % (name, magic, cpu, sub, ftype, flags, ncmds))
    if magic != 0xFEEDFACE or ftype != 2:
        print("  FAIL: not a 32-bit executable"); return False
    le = [s for s in segs if s[0] == "__LINKEDIT"][0]
    if sig is None:
        print("  FAIL: no code signature"); return False
    sig_off, sig_size = sig
    if sig_off + sig_size != len(d) or le[3] + le[4] != len(d):
        print("  FAIL: signature / __LINKEDIT do not end at end of file (%d %d %d vs %d)" % (sig_off, sig_size, le[3] + le[4], len(d))); ok = False
    sb = d[sig_off:sig_off + sig_size]
    smagic, slen, count = struct.unpack(">III", sb[:12])
    if smagic != 0xFADE0CC0 or slen != len(sb):
        print("  FAIL: bad SuperBlob header"); return False
    blobs = {}
    for i in range(count):
        t, o = struct.unpack(">II", sb[12 + 8 * i:20 + 8 * i])
        bm, bl = struct.unpack(">II", sb[o:o + 8])
        blobs[t] = (bm, sb[o:o + bl])
    cd = blobs[0][1]
    (m, l, ver, fl, hash_off, ident_off, nspecial, ncode, limit) = struct.unpack(">IIIIIIIII", cd[:36])
    hsize, htype, _, pagesize_log = struct.unpack(">BBBB", cd[36:40])
    ident = ios4ld.cstr(cd[ident_off:])
    page = 1 << pagesize_log
    bad = 0
    for i in range(ncode):
        h = cd[hash_off + 20 * i:hash_off + 20 * i + 20]
        if hashlib.sha1(d[i * page:min((i + 1) * page, limit)]).digest() != h:
            bad += 1
    if limit != sig_off:
        print("  FAIL: code limit %d != signature offset %d" % (limit, sig_off)); ok = False
    print("  signature: ident %r, version %#x, %d pages, %d bad hashes, entitlements: %s" % (
        ident, ver, ncode, bad, "yes" if 5 in blobs else "no"))
    if 5 in blobs:
        eh = cd[hash_off - 20 * 5:hash_off - 20 * 4]
        if hashlib.sha1(blobs[5][1]).digest() != eh:
            print("  FAIL: entitlements hash mismatch"); ok = False
    if bad:
        ok = False
    return ok


def main(path, want=None):
    d = open(path, "rb").read()
    sl = ios4ld.fat_slices(d)
    good = True
    have = sorted(st for _, st, _, _, _ in sl) if sl else [struct.unpack("<i", d[8:12])[0] & 0xFFFFFF]
    if want is not None and have != sorted(ios4ld.ARCH_SUBTYPES[a] for a in want):
        print("FAIL: slices present %s, expected %s" % (have, want)); good = False
    if sl is None:
        good = check_slice(os.path.basename(path), d)
    else:
        for ct, st, off, size, al in sl:
            if off % (1 << al):
                print("FAIL: slice misaligned"); good = False
            good &= check_slice("%s [subtype %d]" % (os.path.basename(path), st), d[off:off + size])
    print("OK" if good else "FAILED")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2].split(",") if len(sys.argv) > 2 else None))
