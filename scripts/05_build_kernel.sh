#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
mkdir -p -- "$WORK_DIR"
WORK_DIR="$(cd -- "$WORK_DIR" && pwd -P)"

KERNEL_DIR="$WORK_DIR/kernel"
OUT_DIR="$WORK_DIR/out"
TOOLCHAIN_BIN="$WORK_DIR/toolchain/bin"
BUILD_LOG="$WORK_DIR/build.log"
IMAGES_TO_CHECK=(
    "$OUT_DIR/arch/arm64/boot/Image.gz-dtb"
)

test -d "$KERNEL_DIR/.git" || { echo "ERROR: kernel checkout missing; run 01 first." >&2; exit 1; }
test -f "$OUT_DIR/.config" || { echo "ERROR: prepared config missing; run 04 first." >&2; exit 1; }
test -x "$TOOLCHAIN_BIN/clang" || { echo "ERROR: toolchain missing; run 02 first." >&2; exit 1; }
test -d "$KERNEL_DIR/drivers/kernelsu" || { echo "ERROR: SukiSU Nova missing; run 03 first." >&2; exit 1; }

export PATH="$TOOLCHAIN_BIN:$PATH"
export ARCH=arm64
export SUBARCH=arm64
export CC=clang
export LD=ld.lld
export LLVM=1
export LLVM_IAS=1
export CLANG_TRIPLE=aarch64-linux-gnu-
export CROSS_COMPILE=aarch64-linux-gnu-
export CROSS_COMPILE_ARM32=arm-linux-gnueabi-
export CROSS_COMPILE_COMPAT=arm-linux-gnueabi-
export KBUILD_BUILD_USER=qjjer
export KBUILD_BUILD_HOST=cnb
export KBUILD_BUILD_VERSION=1
export LC_ALL=C

cd "$KERNEL_DIR"

echo "[05] Compiler in use: $(command -v clang)"
clang --version | head -n 2

echo "[05] Removing stale kernel images before build..."
rm -f -- "${IMAGES_TO_CHECK[@]}" "$OUT_DIR/arch/arm64/boot/Image.gz"

echo "[05] Building with 8-core runner and make -j6 (do not use nproc here)..."
set +e
make -j6 \
    O=../out \
    ARCH=arm64 \
    CC=clang \
    LD=ld.lld \
    LLVM=1 \
    LLVM_IAS=1 \
    CLANG_TRIPLE="$CLANG_TRIPLE" \
    CROSS_COMPILE="$CROSS_COMPILE" \
    CROSS_COMPILE_ARM32="$CROSS_COMPILE_ARM32" \
    CROSS_COMPILE_COMPAT="$CROSS_COMPILE_COMPAT" \
    KCFLAGS="-Wno-error" 2>&1 | tee "$BUILD_LOG"
build_rc=${PIPESTATUS[0]}
set -e

if [[ "$build_rc" -ne 0 ]]; then
    echo "ERROR: kernel build failed (make exit $build_rc). Full log: $BUILD_LOG" >&2
    echo "       The first compilation errors are the source of truth; no artifact was produced." >&2
    exit 1
fi

echo "[05] Verifying freshly produced kernel image..."
for image in "${IMAGES_TO_CHECK[@]}"; do
    if [[ ! -s "$image" ]]; then
        echo "ERROR: expected kernel image missing or empty: $image" >&2
        exit 1
    fi
    size="$(stat -c '%s' "$image")"
    echo "  OK   $image ($size bytes)"
    file "$image"
done

test -s "$OUT_DIR/arch/arm64/boot/Image.gz-dtb" \
    || { echo "ERROR: Image.gz-dtb was not produced; refusing to package." >&2; exit 1; }

echo "[05] Kernel build completed successfully."
