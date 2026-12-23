#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")"
project=$PWD
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
rev=204d9a62039b78714199e4e77b03d07618af1f3e
jobs=${JOBS:-$(nproc)}

git init -q "$work/linux"
cd "$work/linux"
git remote add origin https://github.com/torvalds/linux.git
# Let checkpatch verify the Fixes line without downloading the old tree.
git fetch -q --no-tags --depth=1 --filter=tree:0 origin \
    e381322b0190c1253d347de3f28b5c37756fb651
git fetch -q --no-tags --depth=1 origin "$rev"
git checkout -q --detach FETCH_HEAD
test "$(git rev-parse HEAD)" = "$rev"
echo "Linux $rev"
patch="$project/0001-leds-uleds.patch"
git apply --check "$patch"
scripts/checkpatch.pl --no-signoff "$patch"
scripts/get_maintainer.pl --no-git --no-git-fallback "$patch"

make -s ARCH=x86_64 tinyconfig
for opt in 64BIT PRINTK TTY SERIAL_8250 SERIAL_8250_CONSOLE BLK_DEV_INITRD \
           BINFMT_ELF BINFMT_SCRIPT DEVTMPFS SYSFS FUTEX POSIX_TIMERS \
           MULTIUSER EPOLL NEW_LEDS LEDS_CLASS LEDS_USER; do
    scripts/config -e "$opt"
done
make -s ARCH=x86_64 olddefconfig
for opt in SERIAL_8250_CONSOLE BLK_DEV_INITRD DEVTMPFS EPOLL LEDS_USER; do
    grep -qx "CONFIG_$opt=y" .config || { echo "Missing $opt"; exit 1; }
done

make -s -j"$jobs" headers_install INSTALL_HDR_PATH="$work/headers"
root="$work/root"
mkdir -p "$root/bin" "$root/dev"
cp "$(command -v busybox)" "$root/bin/"
install -m 755 "$project/init" "$root/init"
cp -r "$project/leds" tools/testing/selftests/
gcc -O2 -Wall -Wextra -Werror -static -isystem "$work/headers/include" \
    tools/testing/selftests/leds/uleds.c -o "$root/uleds"
(cd "$root" && find . -print0 | cpio --null -o -H newc) > "$work/initramfs"

boot() {
    echo "Building $1"
    make -s -j"$jobs" ARCH=x86_64 bzImage
    timeout 90 qemu-system-x86_64 -machine accel=tcg -cpu max -m 256M \
        -kernel arch/x86/boot/bzImage -initrd "$work/initramfs" \
        -append 'console=ttyS0 panic=1 quiet' -nographic -no-reboot -nic none \
        | tr -d '\r' | tee "$work/$1.log"
    grep -Fxq 'ok 1 watch after registration' "$work/$1.log"
}

boot baseline
grep -Fxq '# poll and read succeeded but epoll missed registration' "$work/baseline.log"
grep -Fxq 'not ok 2 watch before registration' "$work/baseline.log"
grep -Fxq 'ULEDS_EXIT=1' "$work/baseline.log"

git apply "$patch"
git diff --check
boot patched
grep -Fxq 'ok 2 watch before registration' "$work/patched.log"
grep -Fxq 'ULEDS_EXIT=0' "$work/patched.log"
echo 'Confirmed: only the pre-registration watch failed, and the patch fixed it.'
