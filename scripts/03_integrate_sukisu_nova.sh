#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
mkdir -p -- "$WORK_DIR"
WORK_DIR="$(cd -- "$WORK_DIR" && pwd -P)"

KERNEL_DIR="$WORK_DIR/kernel"
KSU_DIR="$KERNEL_DIR/KernelSU"
KSU_REPO="${KSU_REPO:-https://github.com/SukiSU-Nova/SukiSU-Nova.git}"
KSU_COMMIT="${KSU_COMMIT:-5a3ec4145059ed2c4f22c70a16a28a616e104c33}"

test -d "$KERNEL_DIR/.git" || { echo "ERROR: kernel checkout missing; run 01 first." >&2; exit 1; }
test -f "$KERNEL_DIR/fs/susfs.c" || { echo "ERROR: fork branch does not contain the SUSFS core." >&2; exit 1; }
test -f "$KERNEL_DIR/include/linux/susfs.h" || { echo "ERROR: fork branch does not contain include/linux/susfs.h." >&2; exit 1; }

echo "[03] Wiring SukiSU Nova builtin-new @ $KSU_COMMIT"
echo "[03] Manual pinned wiring is used; upstream curl/setup.sh and the unreachable mirror are NOT used."

case "$KSU_DIR" in "$KERNEL_DIR"/*) ;; *) echo "ERROR: unsafe KernelSU path" >&2; exit 1;; esac

if [[ -e "$KSU_DIR" ]]; then
    rm -rf -- "$KSU_DIR"
fi

clone_ok=0
for attempt in 1 2 3; do
    echo "[03] Cloning SukiSU-Nova builtin-new (attempt $attempt/3)..."
    if git clone \
        --depth 1 \
        --branch builtin-new \
        --single-branch \
        "$KSU_REPO" \
        "$KSU_DIR"; then
        clone_ok=1
        break
    fi
    rm -rf -- "$KSU_DIR"
    sleep "$((attempt * 5))"
done

if [[ "$clone_ok" -ne 1 ]]; then
    echo "ERROR: failed to clone SukiSU-Nova builtin-new from GitHub." >&2
    exit 1
fi

actual_ksu="$(git -C "$KSU_DIR" rev-parse HEAD)"
if [[ "$actual_ksu" != "$KSU_COMMIT" ]]; then
    echo "ERROR: SukiSU-Nova builtin-new tip drifted from the validated commit." >&2
    echo "  expected: $KSU_COMMIT" >&2
    echo "  actual:   $actual_ksu" >&2
    echo "Review upstream changes before updating KSU_COMMIT." >&2
    exit 1
fi

test -f "$KSU_DIR/kernel/Kconfig" || { echo "ERROR: SukiSU kernel/Kconfig missing." >&2; exit 1; }
test -f "$KSU_DIR/kernel/Makefile" || { echo "ERROR: SukiSU kernel/Makefile missing." >&2; exit 1; }
test -f "$KSU_DIR/kernel/include/uapi/supercall.h" || { echo "ERROR: SukiSU uapi headers missing." >&2; exit 1; }

echo "[03] Creating drivers/kernelsu symlink..."
if [[ -e "$KERNEL_DIR/drivers/kernelsu" && ! -L "$KERNEL_DIR/drivers/kernelsu" ]]; then
    echo "ERROR: drivers/kernelsu exists and is not a symlink; refusing to overwrite." >&2
    exit 1
fi
rm -f -- "$KERNEL_DIR/drivers/kernelsu"
ln -s ../KernelSU/kernel "$KERNEL_DIR/drivers/kernelsu"

test -L "$KERNEL_DIR/drivers/kernelsu" || { echo "ERROR: drivers/kernelsu symlink was not created." >&2; exit 1; }
test -f "$KERNEL_DIR/drivers/kernelsu/Kconfig" || { echo "ERROR: drivers/kernelsu/Kconfig is not reachable." >&2; exit 1; }

echo "[03] Adding KSU entries to drivers/Makefile and drivers/Kconfig..."
if ! grep -q 'kernelsu' "$KERNEL_DIR/drivers/Makefile"; then
    printf "\nobj-\$(CONFIG_KSU) += kernelsu/\n" >> "$KERNEL_DIR/drivers/Makefile"
fi
if ! grep -q 'drivers/kernelsu/Kconfig' "$KERNEL_DIR/drivers/Kconfig"; then
    sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' "$KERNEL_DIR/drivers/Kconfig"
fi

grep -Fq "obj-\$(CONFIG_KSU) += kernelsu/" "$KERNEL_DIR/drivers/Makefile" \
    || { echo "ERROR: drivers/Makefile KSU entry missing." >&2; exit 1; }
grep -Fq 'source "drivers/kernelsu/Kconfig"' "$KERNEL_DIR/drivers/Kconfig" \
    || { echo "ERROR: drivers/Kconfig KSU source entry missing." >&2; exit 1; }

echo "[03] Verifying Nova Kconfig symbols required by the build fragment..."
for sym in KSU KSU_SUSFS KSU_SUSFS_INLINE_HOOK KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT \
           KSU_SUSFS_SUS_KSTAT KSU_SUSFS_SPOOF_UNAME KSU_SUSFS_ENABLE_LOG \
           KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
           KSU_SUSFS_OPEN_REDIRECT KSU_SUSFS_SUS_MAP KSU_SUSFS_PRIORITY_UID_FILTER; do
    grep -Eq "^[[:space:]]*config ${sym}$" "$KERNEL_DIR/drivers/kernelsu/Kconfig" \
        || { echo "ERROR: Nova Kconfig is missing symbol $sym." >&2; exit 1; }
done

if grep -Eq 'CONFIG_KSU_MANUAL_HOOK|CONFIG_KSU_TRACEPOINT_HOOK' "$KERNEL_DIR/drivers/kernelsu/Kconfig"; then
    echo "ERROR: obsolete KSU_MANUAL_HOOK/TRACEPOINT_HOOK symbols unexpectedly present." >&2
    exit 1
fi

test -f "$KERNEL_DIR/drivers/kernelsu/extension/susfs_extension.c" \
    || { echo "ERROR: Nova SUSFS extension glue missing." >&2; exit 1; }
test -f "$KERNEL_DIR/drivers/kernelsu/selinux/rules.c" \
    || { echo "ERROR: Nova SELinux rules compatibility code missing." >&2; exit 1; }

echo "[03] SukiSU Nova commit: $actual_ksu"
echo "[03] drivers/kernelsu -> $(readlink "$KERNEL_DIR/drivers/kernelsu")"
echo "[03] SukiSU Nova builtin-new wired successfully."
