#!/usr/bin/env python3
"""Compares two results of one captured dispatch, binding by binding.

    compare.py <capture> <a> <b> [-v]

<a> and <b> are "before", "game" (the capture's own inputs / outputs) or a cs-replay output folder,
with "@<i>" for the dispatch (default 0). Only written bindings are listed, with every dword that
differs (in ulps and as floats) and the NaN / infinity count of each side."""
import struct
import sys
from pathlib import Path


def manifest(capture):
    bindings = []
    for line in (capture / "manifest.txt").read_text().splitlines():
        key, *v = line.split()
        if key == "binding":
            bindings.append(dict(n=int(v[0]), region=int(v[1]), offset=int(v[2]), size=int(v[3]),
                                 guest=int(v[4], 16), written=int(v[5])))
    return bindings


def load(capture, spec, region):
    name, _, i = spec.partition("@")
    if name == "before":
        return (capture / f"region{region}.before").read_bytes()
    if name == "game":
        return (capture / f"region{region}.after").read_bytes()
    return (Path(name) / f"region{region}.{i or 0}").read_bytes()


def bad(word):
    return (word & 0x7F800000) == 0x7F800000


def value(word):
    return struct.unpack("<f", struct.pack("<I", word))[0]


def ulps(a, b):
    def order(w):
        return 0x80000000 - w if w & 0x80000000 else w
    return abs(order(a) - order(b))


def compare(capture, a, b):
    """one row per written binding: (binding, dwords, differing, max ulps, bad in a, bad in b, list)"""
    rows = []
    for m in manifest(capture):
        if not m["written"]:
            continue
        span = slice(m["offset"], m["offset"] + m["size"] // 4 * 4)
        x = load(capture, a, m["region"])[span]
        y = load(capture, b, m["region"])[span]
        wa = struct.unpack(f"<{len(x) // 4}I", x)
        wb = struct.unpack(f"<{len(y) // 4}I", y)
        diff = [(k, p, q) for k, (p, q) in enumerate(zip(wa, wb)) if p != q]
        rows.append((m, len(wa), len(diff), max((ulps(p, q) for _, p, q in diff), default=0),
                     sum(map(bad, wa)), sum(map(bad, wb)), diff))
    return rows


def main():
    capture, a, b = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
    verbose = "-v" in sys.argv[4:]
    total = 0
    for m, n, d, u, bad_a, bad_b, diff in compare(capture, a, b):
        total += d
        if d or bad_a or bad_b:
            print(f"binding {m['n']:2} {m['guest']:#x} {n} dwords: {d} differ (max {u} ulps), "
                  f"NaN/Inf {bad_a} / {bad_b}")
            if verbose:
                for k, p, q in diff[:8]:
                    print(f"      [{k}] {p:08x} {value(p):.6g} | {q:08x} {value(q):.6g}")
    print(f"total differing dwords: {total}")


if __name__ == "__main__":
    main()
