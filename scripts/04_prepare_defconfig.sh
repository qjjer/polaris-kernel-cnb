#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
mkdir -p -- "$WORK_DIR"
WORK_DIR="$(cd -- "$WORK_DIR" && pwd -P)"

KERNEL_DIR="$WORK_DIR/kernel"
OUT_DIR="$WORK_DIR/out"

test -d "$KERNEL_DIR/.git" || { echo "ERROR: kernel checkout missing; run 01 first." >&2; exit 1; }
test -d "$KERNEL_DIR/drivers/kernelsu" || { echo "ERROR: SukiSU Nova is not wired; run 03 first." >&2; exit 1; }

case "$OUT_DIR" in "$WORK_DIR"/out) ;; *) echo "ERROR: unsafe OUT_DIR: $OUT_DIR" >&2; exit 1;; esac
rm -rf -- "$OUT_DIR"
mkdir -p -- "$OUT_DIR"

FRAGMENT="$OUT_DIR/polaris-sukisu-nova.config"
cat > "$FRAGMENT" <<'EOF'
# SukiSU Nova builtin-new (Nova Kconfig symbols; default LZ4 is a source change)
CONFIG_KSU=y
CONFIG_KSU_SUSFS=y
CONFIG_KSU_SUSFS_INLINE_HOOK=y
CONFIG_KSU_SUSFS_SUS_PATH=y
CONFIG_KSU_SUSFS_SUS_MOUNT=y
CONFIG_KSU_SUSFS_SUS_KSTAT=y
CONFIG_KSU_SUSFS_SPOOF_UNAME=y
# CONFIG_KSU_SUSFS_ENABLE_LOG is not set
CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
CONFIG_KSU_SUSFS_SUS_MAP=y
CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y

# ZRAM: 4.9 has no CONFIG_ZRAM_DEF_COMP_LZ4 symbol. The fork's
# zram_drv.c:43 sets default_compressor = "lz4"; CRYPTO_LZ4 makes zcomp
# register the "lz4" backend.
CONFIG_ZRAM=y
CONFIG_CRYPTO_LZ4=y
EOF

cd "$KERNEL_DIR"
export ARCH=arm64
export SUBARCH=arm64

echo "[04] Generating base config: vendor/xiaomi/mi845_defconfig"
make O=../out ARCH=arm64 vendor/xiaomi/mi845_defconfig

test -f ../out/.config || { echo "ERROR: base ../out/.config was not generated." >&2; exit 1; }

echo "[04] Merging polaris.config and SukiSU/ZRAM fragment..."
bash scripts/kconfig/merge_config.sh \
    -O ../out \
    ../out/.config \
    arch/arm64/configs/vendor/xiaomi/polaris.config \
    "$FRAGMENT"

test -f ../out/.config || { echo "ERROR: merged ../out/.config is missing." >&2; exit 1; }

echo "[04] Running olddefconfig to resolve all dependencies..."
make O=../out ARCH=arm64 olddefconfig

test -f ../out/.config || { echo "ERROR: final ../out/.config is missing." >&2; exit 1; }

echo "[04] ZRAM-related .config values (CONFIG_ZRAM_DEF_COMP_LZ4 does not exist in this 4.9 tree):"
grep -E '^CONFIG_(ZRAM|CRYPTO_LZ4|ZSMALLOC)=' ../out/.config || true

echo "[04] Required config checks:"
required_yes=(
    CONFIG_KSU
    CONFIG_KSU_SUSFS
    CONFIG_KSU_SUSFS_INLINE_HOOK
    CONFIG_KSU_SUSFS_SUS_PATH
    CONFIG_KSU_SUSFS_SUS_MOUNT
    CONFIG_KSU_SUSFS_SUS_KSTAT
    CONFIG_KSU_SUSFS_SPOOF_UNAME
    CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS
    CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
    CONFIG_KSU_SUSFS_OPEN_REDIRECT
    CONFIG_KSU_SUSFS_SUS_MAP
    CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER
    CONFIG_ZRAM
    CONFIG_CRYPTO_LZ4
    CONFIG_ZSMALLOC
    CONFIG_KALLSYMS_ALL
    CONFIG_SECURITY_SELINUX
)

missing=()
for sym in "${required_yes[@]}"; do
    if grep -qx "${sym}=y" ../out/.config; then
        echo "  OK   ${sym}=y"
    else
        actual="$(grep -E "^${sym}=" ../out/.config || true)"
        if [[ -z "$actual" ]]; then
            actual="<missing>"
        fi
        echo "  FAIL ${sym}=y (actual: ${actual})"
        missing+=("${sym}=y")
    fi
done

if grep -qx 'CONFIG_KSU_SUSFS_ENABLE_LOG=y' ../out/.config; then
    echo "  FAIL CONFIG_KSU_SUSFS_ENABLE_LOG should be disabled for the production build."
    missing+=("CONFIG_KSU_SUSFS_ENABLE_LOG should not be y")
else
    echo "  OK   CONFIG_KSU_SUSFS_ENABLE_LOG is not y"
fi

if grep -Eq '^CONFIG_KSU_(MANUAL_HOOK|TRACEPOINT_HOOK)=' ../out/.config; then
    echo "  FAIL obsolete CONFIG_KSU_MANUAL_HOOK/CONFIG_KSU_TRACEPOINT_HOOK appeared in .config."
    missing+=("obsolete KSU manual/tracepoint hook config")
fi

echo "[04] Source-level default-LZ4 checks:"
zram_src_check=0
grep -Fq 'static const char *default_compressor = "lz4";' \
    drivers/block/zram/zram_drv.c \
    || { echo "  FAIL zram_drv.c default compressor != \"lz4\""; zram_src_check=1; }
grep -Fq '"lz4"' drivers/block/zram/zcomp.c \
    || { echo "  FAIL zcomp.c lz4 backend entry missing"; zram_src_check=1; }
if grep -Fq 'default_compressor = "lzo";' drivers/block/zram/zram_drv.c; then
    echo "  FAIL zram_drv.c still defaults to lzo"
    zram_src_check=1
fi
if (( zram_src_check == 0 )); then
    echo "  OK   zram_drv.c default_compressor = \"lz4\"; zcomp.c registers \"lz4\""
else
    missing+=("source-level default_compressor/lz4 backend verification")
fi

if (( ${#missing[@]} > 0 )); then
    echo "ERROR: defconfig/source validation failed; missing or mismatched items:" >&2
    printf '  - %s\n' "${missing[@]}" >&2
    exit 1
fi

echo "[04] Defconfig and ZRAM default-LZ4 validation passed."
