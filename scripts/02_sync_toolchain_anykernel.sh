#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
mkdir -p -- "$WORK_DIR"
WORK_DIR="$(cd -- "$WORK_DIR" && pwd -P)"

CLANG_URL="${CLANG_URL:-https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/android16-release/clang-r547379.tar.gz}"
ANYKERNEL3_REPO="${ANYKERNEL3_REPO:-https://github.com/osm0sis/AnyKernel3.git}"
ANYKERNEL3_COMMIT="${ANYKERNEL3_COMMIT:-41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1}"

TOOLCHAIN_ROOT="$WORK_DIR/toolchain/clang"
TOOLCHAIN_BIN_LINK="$WORK_DIR/toolchain/bin"
CLANG_ARCHIVE="$WORK_DIR/toolchain/clang-toolchain.tar.gz"
AK_DIR="$WORK_DIR/AnyKernel3"

case "$TOOLCHAIN_ROOT" in "$WORK_DIR"/toolchain/*) ;; *) echo "ERROR: unsafe toolchain path" >&2; exit 1;; esac
case "$AK_DIR" in "$WORK_DIR"/*) ;; *) echo "ERROR: unsafe AnyKernel3 path" >&2; exit 1;; esac

echo "[02] Preparing Clang toolchain from: $CLANG_URL"
if [[ ! -x "$TOOLCHAIN_ROOT/bin/clang" && ! -x "$TOOLCHAIN_BIN_LINK/clang" ]]; then
    rm -rf -- "$TOOLCHAIN_ROOT" "$TOOLCHAIN_BIN_LINK" "$CLANG_ARCHIVE"
    mkdir -p -- "$TOOLCHAIN_ROOT"
    curl -fL --retry 5 --retry-delay 5 --connect-timeout 30 \
        -o "$CLANG_ARCHIVE" "$CLANG_URL"
    tar -xzf "$CLANG_ARCHIVE" -C "$TOOLCHAIN_ROOT"
fi

if [[ ! -x "$TOOLCHAIN_ROOT/bin/clang" ]]; then
    actual_clang="$(find "$TOOLCHAIN_ROOT" -maxdepth 6 -type f -path '*/bin/clang' -print -quit 2>/dev/null || true)"
    if [[ -z "$actual_clang" ]]; then
        echo "ERROR: clang binary not found under $TOOLCHAIN_ROOT after extraction." >&2
        echo "       Check CLANG_URL and archive layout; do not fall back silently to system clang." >&2
        exit 1
    fi
    ln -sfn "$(dirname -- "$actual_clang")" "$TOOLCHAIN_BIN_LINK"
fi

if [[ -x "$TOOLCHAIN_ROOT/bin/clang" ]]; then
    ln -sfn "$TOOLCHAIN_ROOT/bin" "$TOOLCHAIN_BIN_LINK"
fi

for tool in clang ld.lld llvm-ar llvm-nm llvm-objcopy llvm-objdump; do
    if [[ ! -x "$TOOLCHAIN_BIN_LINK/$tool" ]]; then
        echo "ERROR: required toolchain binary missing: $TOOLCHAIN_BIN_LINK/$tool" >&2
        exit 1
    fi
done

echo "[02] Clang version:"
"$TOOLCHAIN_BIN_LINK/clang" --version | head -n 2
echo "[02] LLD version:"
"$TOOLCHAIN_BIN_LINK/ld.lld" --version | head -n 1

echo "[02] Preparing AnyKernel3 at pinned commit $ANYKERNEL3_COMMIT"
rm -rf -- "$AK_DIR"
git clone --no-checkout "$ANYKERNEL3_REPO" "$AK_DIR"
git -C "$AK_DIR" fetch --depth 1 origin "$ANYKERNEL3_COMMIT"
git -C "$AK_DIR" -c advice.detachedHead=false checkout --detach FETCH_HEAD
actual_ak="$(git -C "$AK_DIR" rev-parse HEAD)"
if [[ "$actual_ak" != "$ANYKERNEL3_COMMIT" ]]; then
    echo "ERROR: AnyKernel3 checkout mismatch: expected $ANYKERNEL3_COMMIT, got $actual_ak" >&2
    exit 1
fi

test -f "$AK_DIR/anykernel.sh" || { echo "ERROR: AnyKernel3/anykernel.sh missing." >&2; exit 1; }
test -f "$AK_DIR/META-INF/com/google/android/update-binary" || { echo "ERROR: AnyKernel3 update-binary missing." >&2; exit 1; }
test -f "$AK_DIR/META-INF/com/google/android/updater-script" || { echo "ERROR: AnyKernel3 updater-script missing." >&2; exit 1; }
test -f "$AK_DIR/tools/ak3-core.sh" || { echo "ERROR: AnyKernel3 ak3-core.sh missing." >&2; exit 1; }

echo "[02] Template block-device variable spelling check:"
grep -in '^block=' "$AK_DIR/anykernel.sh"
grep -qx 'BLOCK=/dev/block/platform/omap/omap_hsmmc.0/by-name/boot;' "$AK_DIR/anykernel.sh" \
    || { echo "ERROR: this AnyKernel3 template does not match the verified upstream template." >&2; exit 1; }

echo "[02] Toolchain and AnyKernel3 are ready."
