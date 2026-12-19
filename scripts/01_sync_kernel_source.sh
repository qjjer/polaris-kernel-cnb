#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
mkdir -p -- "$WORK_DIR"
WORK_DIR="$(cd -- "$WORK_DIR" && pwd -P)"

KERNEL_REPO="${KERNEL_REPO:-https://github.com/qjjer/android_kernel_xiaomi_sdm845.git}"
KERNEL_BRANCH="${KERNEL_BRANCH:-polaris-sukisu-nova-susfs}"
KERNEL_BASE_COMMIT="${KERNEL_BASE_COMMIT:-b6fde6a2f450b5bac9a3db05b3cae3aa835be608}"
KERNEL_TARGET_COMMIT="${KERNEL_TARGET_COMMIT:-7663113dde0cba83874a0bf2d2cd7724ea735438}"
KERNEL_DIR="$WORK_DIR/kernel"

case "$KERNEL_DIR" in
    "$WORK_DIR"/*) ;;
    *)
        echo "ERROR: refusing to manage kernel path outside WORK_DIR: $KERNEL_DIR" >&2
        exit 1
        ;;
esac

echo "[01] Kernel source: $KERNEL_REPO"
echo "[01] Branch: $KERNEL_BRANCH"
echo "[01] Target commit: $KERNEL_TARGET_COMMIT"

if [[ -d "$KERNEL_DIR" ]]; then
    echo "[01] Removing previous kernel checkout at $KERNEL_DIR"
    rm -rf -- "$KERNEL_DIR"
fi

clone_ok=0
for attempt in 1 2 3; do
    echo "[01] Cloning fork (attempt $attempt/3)..."
    if git clone \
        --depth 1 \
        --branch "$KERNEL_BRANCH" \
        --single-branch \
        "$KERNEL_REPO" \
        "$KERNEL_DIR"; then
        clone_ok=1
        break
    fi
    rm -rf -- "$KERNEL_DIR"
    sleep "$((attempt * 5))"
done

if [[ "$clone_ok" -ne 1 ]]; then
    echo "ERROR: failed to clone $KERNEL_REPO branch $KERNEL_BRANCH." >&2
    echo "       Confirm the fork/branch exists and is readable without credentials." >&2
    exit 1
fi

actual_commit="$(git -C "$KERNEL_DIR" rev-parse HEAD)"
if [[ "$actual_commit" != "$KERNEL_TARGET_COMMIT" ]]; then
    echo "ERROR: fork branch tip is not the commit this pipeline was validated against." >&2
    echo "  expected: $KERNEL_TARGET_COMMIT" >&2
    echo "  actual:   $actual_commit" >&2
    echo "Update KERNEL_TARGET_COMMIT in .cnb.yml after reviewing the new kernel commits." >&2
    exit 1
fi

if ! git -C "$KERNEL_DIR" merge-base --is-ancestor "$KERNEL_BASE_COMMIT" HEAD 2>/dev/null; then
    # A depth-1 clone may not retain the parent object. The exact target commit
    # check above is authoritative; only report this if the object is present.
    if git -C "$KERNEL_DIR" cat-file -e "${KERNEL_BASE_COMMIT}^{commit}" 2>/dev/null; then
        echo "ERROR: kernel target is not descended from the pinned official base." >&2
        exit 1
    fi
fi

git -C "$KERNEL_DIR" log --format='%H %s' -4

echo "[01] Checking baseline version and required port markers..."
test -f "$KERNEL_DIR/Makefile"
grep -qx 'VERSION = 4' "$KERNEL_DIR/Makefile" || { echo "ERROR: kernel VERSION is not 4." >&2; exit 1; }
grep -qx 'PATCHLEVEL = 9' "$KERNEL_DIR/Makefile" || { echo "ERROR: kernel PATCHLEVEL is not 9." >&2; exit 1; }
grep -qx 'SUBLEVEL = 337' "$KERNEL_DIR/Makefile" || { echo "ERROR: kernel SUBLEVEL is not 337." >&2; exit 1; }

test -f "$KERNEL_DIR/fs/susfs.c" || { echo "ERROR: fs/susfs.c is missing from fork branch." >&2; exit 1; }
test -f "$KERNEL_DIR/include/linux/susfs.h" || { echo "ERROR: include/linux/susfs.h is missing." >&2; exit 1; }
test -f "$KERNEL_DIR/include/linux/susfs_def.h" || { echo "ERROR: include/linux/susfs_def.h is missing." >&2; exit 1; }

grep -Fq 'static const char *default_compressor = "lz4";' "$KERNEL_DIR/drivers/block/zram/zram_drv.c" \
    || { echo "ERROR: ZRAM default compressor is not the expected lz4 source change." >&2; exit 1; }
grep -Fq '#define SUSFS_VERSION "v2.4.0"' "$KERNEL_DIR/include/linux/susfs.h" \
    || { echo "ERROR: SUSFS_VERSION is not v2.4.0." >&2; exit 1; }
grep -Fq '#ifdef CONFIG_KSU_SUSFS' "$KERNEL_DIR/fs/exec.c" \
    || { echo "ERROR: SUSFS execve inline hook marker is missing." >&2; exit 1; }
grep -Fq 'CONFIG_KSU_SUSFS_SUS_MAP' "$KERNEL_DIR/mm/memory.c" \
    || { echo "ERROR: SUSFS SUS_MAP inline hook marker is missing." >&2; exit 1; }
grep -Fq "obj-\$(CONFIG_KSU_SUSFS) += susfs.o" "$KERNEL_DIR/fs/Makefile" \
    || { echo "ERROR: fs/Makefile does not build fs/susfs.c." >&2; exit 1; }
grep -Fq 'totalram_pages + total_swap_pages' "$KERNEL_DIR/fs/proc/base.c" \
    || { echo "ERROR: fs/proc/base.c lost the official 4.9 totalram_pages baseline." >&2; exit 1; }
if grep -Fq 'totalram_pages()' "$KERNEL_DIR/fs/proc/base.c"; then
    echo "ERROR: donor-only totalram_pages() backport leaked into fs/proc/base.c." >&2
    exit 1
fi

if [[ -n "$(git -C "$KERNEL_DIR" status --porcelain --untracked-files=no)" ]]; then
    echo "ERROR: fresh kernel checkout has tracked modifications before integration." >&2
    git -C "$KERNEL_DIR" status --short
    exit 1
fi

echo "[01] Kernel source verified at $actual_commit."
