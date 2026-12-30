#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Pack a kernel like the stock boot image. The LK7 boot image holds only the
# kernel, the ramdisks are in init_boot and vendor_boot.
# usage: make_boot.sh Image.lz4 boot.img
set -euo pipefail
[ $# = 2 ] || { sed -n 3,5p "$0"; exit 1; }

magic=$(od -An -tx1 -N4 "$1" | tr -d ' ')
[ "$magic" = 02214c18 ] || { echo "$1 is not an lz4 (legacy) kernel" >&2; exit 1; }

mkbootimg --header_version 4 --kernel "$1" --output "$2"

# Same rollback index and dates as stock: Android ties the encryption keys of the
# user data to the security patch date. Not signed, so the bootloader must be
# unlocked.
avbtool add_hash_footer --image "$2" --partition_name boot --partition_size 67108864 \
    --algorithm NONE --rollback_index 7 \
    --prop com.android.build.boot.os_version:14 \
    --prop com.android.build.boot.fingerprint:transsion/tssi/tssi:14/UP1A.231005.007/301650065:user/release-keys \
    --prop com.android.build.boot.security_patch:2026-04-05
