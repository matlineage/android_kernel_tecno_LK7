#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Build the LK7 kernel: Google's source, Google's compiler, our settings and patches.
# Result: out/boot.img. See README.md.
set -euo pipefail
cd "$(dirname "$0")"
TOP=$PWD

# The commit and compiler of the stock kernel, 6.1.157-android14-11-ga8b0b542991e
KERNEL_URL=https://android.googlesource.com/kernel/common
KERNEL_COMMIT=a8b0b542991eabd473658cc6e32f4d7eb5bcfc9c
CLANG=clang-r487747c
CLANG_COMMIT=382db94fa9597402b69e252c36bf9902cc283b82
CLANG_URL=https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/$CLANG_COMMIT/$CLANG.tar.gz

JOBS=${JOBS:-$(nproc)}
SRC=$TOP/src
CC_DIR=$TOP/toolchain/$CLANG
OBJ=$TOP/out/obj

missing=
for tool in git curl make flex bison bc perl python3 rsync cpio lz4 pahole openssl gcc mkbootimg avbtool; do
    command -v $tool >/dev/null || missing+=" $tool"
done
for header in openssl/ssl.h gelf.h; do
    echo "#include <$header>" | gcc -E - >/dev/null 2>&1 || missing+=" $header"
done
if [ -n "$missing" ]; then
    echo "Missing:$missing" >&2
    echo "Debian/Ubuntu: apt install git curl make flex bison bc perl python3 rsync cpio lz4 \\" >&2
    echo "    dwarves openssl gcc libc6-dev libssl-dev libelf-dev mkbootimg avbtool" >&2
    exit 1
fi

if [ ! -x "$CC_DIR/bin/clang" ]; then
    echo "== Compiler"
    rm -rf "$CC_DIR.tmp"
    mkdir -p "$CC_DIR.tmp"
    curl -fL --retry 3 "$CLANG_URL" | tar -xz -C "$CC_DIR.tmp"
    mv "$CC_DIR.tmp" "$CC_DIR"
fi

if [ ! -d "$SRC/.git" ]; then
    echo "== Kernel source"
    git init -q "$SRC"
fi
cd "$SRC"
if ! git cat-file -e "$KERNEL_COMMIT^{commit}" 2>/dev/null; then
    git fetch --depth 1 "$KERNEL_URL" "$KERNEL_COMMIT"
fi
if [ -n "$(git status --porcelain)" ]; then
    echo "src/ has changes that are not in patches/. Save them first, for example:" >&2
    echo "    git -C src diff > patches/0001-my-change.patch && git -C src checkout ." >&2
    exit 1
fi
git -c advice.detachedHead=false checkout -q "$KERNEL_COMMIT"
for patch in "$TOP"/patches/*.patch; do
    [ -e "$patch" ] || continue
    echo "== ${patch##*/}"
    git apply --index "$patch"
done
if ! git diff --cached --quiet; then
    git -c user.name=build -c user.email=build@localhost commit -q -m "patches/"
fi

echo "== Settings"
export PATH=$CC_DIR/bin:$PATH
export KCFLAGS=-D__ANDROID_COMMON_KERNEL__
# LOCALVERSION= stops the build from adding a "+" to the version
MAKE=(make -j"$JOBS" O="$OBJ" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION=)
# For helper programs that run on the build computer, not for the kernel:
# glibc 2.43 and newer cause a const warning in libbpf, which stops at warnings.
# OpenSSL 4 has no engines. They are only for keys on smart cards, and these are
# the two switches that sign-file and extract-cert have to leave them out.
MAKE+=(HOSTCFLAGS="-g -O2 -Wno-incompatible-pointer-types-discards-qualifiers -DOPENSSL_NO_ENGINE -DOPENSSL_IS_BORINGSSL")
mkdir -p "$OBJ"
"${MAKE[@]}" gki_defconfig

# Offer drivers the same symbols as Google's build, no more
for list in android/abi_gki_aarch64*; do
    case $list in *.stg*) continue ;; esac
    sed -e 's/#.*//' -e '/^\[/d' -e 's/[[:space:]]//g' -e '/^$/d' "$list"
done | sort -u > "$OBJ/abi_symbollist.raw"
{
    cat "$TOP/config/lk7.config"
    echo "CONFIG_TRIM_UNUSED_KSYMS=y"
    echo "CONFIG_UNUSED_KSYMS_WHITELIST=\"$OBJ/abi_symbollist.raw\""
} > "$OBJ/lk7.config"
KCONFIG_CONFIG=$OBJ/.config scripts/kconfig/merge_config.sh -m -O "$OBJ" "$OBJ/.config" "$OBJ/lk7.config"
"${MAKE[@]}" olddefconfig

echo "== Build"
"${MAKE[@]}" Image.lz4 modules
cp "$OBJ/arch/arm64/boot/Image.lz4" "$OBJ/.config" "$OBJ/vmlinux.symvers" "$TOP/out/"

echo "== Check"
"$TOP/tools/check_kernel.py" "$OBJ"
"$TOP/tools/make_boot.sh" "$TOP/out/Image.lz4" "$TOP/out/boot.img"
"${MAKE[@]}" -s kernelrelease
sha256sum "$TOP/out/boot.img"
