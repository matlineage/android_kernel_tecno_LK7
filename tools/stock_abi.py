#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Write stock/abi.txt: what the stock drivers need from the kernel.

usage: stock_abi.py DIR... > stock/abi.txt
Each DIR holds the .ko files of one partition: vendor_boot, vendor_dlkm,
odm_dlkm and system_dlkm. Only needed again after a firmware update.
"""
import os
import struct
import sys


def parse(path):
    """Return ({needed symbol: crc}, {exported symbols})."""
    data = open(path, "rb").read()
    offset = struct.unpack_from("<Q", data, 40)[0]
    count, names = struct.unpack_from("<HH", data, 60)
    sections = [struct.unpack_from("<IIQQQQIIQQ", data, offset + 64 * i) for i in range(count)]

    def text(table, pos):
        start = table[4] + pos
        return data[start:data.index(b"\0", start)].decode()

    needs, exports = {}, set()
    for sec in sections:
        if text(sections[names], sec[0]) == "__versions":
            for pos in range(sec[4], sec[4] + sec[5], 64):
                crc = struct.unpack_from("<Q", data, pos)[0] & 0xFFFFFFFF
                needs[data[pos + 8:pos + 64].split(b"\0")[0].decode()] = crc
        elif sec[1] == 2:
            for pos in range(sec[4], sec[4] + sec[5], 24):
                name = text(sections[sec[6]], struct.unpack_from("<I", data, pos)[0])
                if name.startswith("__ksymtab_"):
                    exports.add(name[len("__ksymtab_"):])
    return needs, exports


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    needs, exports, modules = {}, set(), 0
    for top in sys.argv[1:]:
        found = [os.path.join(r, f) for r, _, fs in os.walk(top) for f in fs if f.endswith(".ko")]
        if not found:
            sys.exit(f"no modules in {top}")
        for path in found:
            n, e = parse(path)
            if not n:
                sys.exit(f"{path}: no symbol versions")
            for sym, crc in n.items():
                if needs.setdefault(sym, crc) != crc:
                    sys.exit(f"{path}: {sym} has two different versions")
            exports |= e
            modules += 1
    print(f"# Made by tools/stock_abi.py from {modules} stock modules.")
    print("# need: symbol the kernel must have, with this version. module: comes from a module.")
    for sym in sorted(set(needs) - exports):
        print(f"need 0x{needs[sym]:08x} {sym}")
    for sym in sorted(exports):
        print(f"module {sym}")


if __name__ == "__main__":
    main()
