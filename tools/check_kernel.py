#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check on the computer that a kernel fits the stock drivers.

usage: check_kernel.py BUILD_DIR
Reads vmlinux.symvers and .config of the build. Exit code 1 means do not flash.
"""
import os
import re
import sys

STOCK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "stock")

# Settings that may differ without affecting the drivers: ours (MODULE_SCMVERSION goes
# with LOCALVERSION_AUTO), and ones that depend on the build computer.
ALLOWED = re.compile(r"CONFIG_(LOCALVERSION|LOCALVERSION_AUTO|MODULE_SIG_PROTECT|"
                     r"MODULE_SCMVERSION|UNUSED_KSYMS_WHITELIST|CC_VERSION_TEXT|"
                     r"CC_CAN_LINK|CC_CAN_LINK_STATIC|UAPI_HEADER_TEST|PAHOLE_\w+)$")


def config(path):
    result = {}
    for line in open(path):
        if m := re.match(r"(CONFIG_\w+)=(.*)", line):
            result[m[1]] = m[2]
    return result


def report(title, items):
    print(f"{'FAIL' if items else 'ok  '} {title}" + (f": {len(items)}" if items else ""))
    for item in items[:20]:
        print(f"       {item}")
    return bool(items)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    need, modules = {}, set()
    for line in open(os.path.join(STOCK, "abi.txt")):
        part = line.split()
        if part[0] == "need":
            need[part[2]] = int(part[1], 16)
        elif part[0] == "module":
            modules.add(part[1])

    have = {}
    for line in open(os.path.join(sys.argv[1], "vmlinux.symvers")):
        part = line.split("\t")
        if part[2] == "vmlinux":
            have[part[1]] = int(part[0], 16)
    if not need or not have:
        sys.exit("FAIL empty symbol list")
    print(f"     stock drivers need {len(need)} kernel symbols, this kernel has {len(have)}")

    new, old = config(os.path.join(sys.argv[1], ".config")), config(os.path.join(STOCK, "config"))
    changed = [f"{k}: stock {old.get(k, 'n')}, here {new.get(k, 'n')}"
               for k in sorted(set(new) | set(old))
               if new.get(k) != old.get(k) and not ALLOWED.match(k)]

    bad = [
        report("symbols missing", sorted(s for s in need if s not in have)),
        report("symbols with a different version",
               sorted(s for s in need if s in have and have[s] != need[s])),
        report("symbols that a stock driver also defines", sorted(modules & set(have))),
        report("Google's modules are accepted (MODULE_SIG_PROTECT off)",
               ["CONFIG_MODULE_SIG_PROTECT=y"] if "CONFIG_MODULE_SIG_PROTECT" in new else []),
    ]
    print(f"{'note' if changed else 'ok  '} settings that differ from stock: {len(changed)}")
    for line in changed:
        print(f"       {line}")
    print("DO NOT FLASH" if any(bad) else "PASS")
    return any(bad)


if __name__ == "__main__":
    sys.exit(main())
