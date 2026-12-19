#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
mkdir -p -- "$WORK_DIR"
WORK_DIR="$(cd -- "$WORK_DIR" && pwd -P)"

OUT_DIR="$WORK_DIR/out"
AK_DIR="$WORK_DIR/AnyKernel3"
DIST_DIR="$WORK_DIR/dist"
ZIP_NAME="${ZIP_NAME:-polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip}"
BOOT_DEVICE="/dev/block/bootdevice/by-name/boot"
IMAGE="$OUT_DIR/arch/arm64/boot/Image.gz-dtb"

test -f "$AK_DIR/anykernel.sh" || { echo "ERROR: AnyKernel3/anykernel.sh missing; run 02 first." >&2; exit 1; }
test -f "$AK_DIR/META-INF/com/google/android/update-binary" || { echo "ERROR: AnyKernel3 update-binary missing." >&2; exit 1; }
test -s "$IMAGE" || { echo "ERROR: built Image.gz-dtb missing; run 05 first." >&2; exit 1; }

case "$DIST_DIR" in "$WORK_DIR"/dist) ;; *) echo "ERROR: unsafe DIST_DIR: $DIST_DIR" >&2; exit 1;; esac
case "$ZIP_NAME" in *' '*|*'/'*|*..*) echo "ERROR: ZIP_NAME must not contain spaces, slashes or '..': $ZIP_NAME" >&2; exit 1;; esac

cd "$AK_DIR"

echo "[06] AnyKernel3 template fields before modification:"
grep -inE '^(block|IS_SLOT_DEVICE|do\.devicecheck|device\.name[1-5]|kernel\.string)=' anykernel.sh || true

# The verified osm0sis template uses uppercase BLOCK=. Check case-insensitively
# first as required, then assert the exact spelling before editing it.
block_matches="$(grep -ic '^block=' anykernel.sh || true)"
if [[ "$block_matches" -ne 1 ]]; then
    echo "ERROR: expected exactly one active block= line in anykernel.sh, found: $block_matches" >&2
    grep -in 'block=' anykernel.sh || true
    exit 1
fi
if ! grep -q '^BLOCK=' anykernel.sh; then
    echo "ERROR: active block variable is not uppercase BLOCK= as verified for this template." >&2
    grep -in 'block=' anykernel.sh || true
    exit 1
fi

echo "[06] Explicitly setting polaris boot device and AnyKernel3 properties..."
sed -i \
    -e 's|^kernel\.string=.*|kernel.string=Polaris LineageOS 22.2 Kernel (SukiSU Nova + SUSFS)|' \
    -e 's|^do\.devicecheck=.*|do.devicecheck=1|' \
    -e 's|^do\.modules=.*|do.modules=0|' \
    -e 's|^do\.systemless=.*|do.systemless=1|' \
    -e 's|^do\.cleanup=.*|do.cleanup=1|' \
    -e 's|^do\.cleanuponabort=.*|do.cleanuponabort=0|' \
    -e 's|^device\.name1=.*|device.name1=polaris|' \
    -e 's|^device\.name2=.*|device.name2=|' \
    -e 's|^device\.name3=.*|device.name3=|' \
    -e 's|^device\.name4=.*|device.name4=|' \
    -e 's|^device\.name5=.*|device.name5=|' \
    -e "s|^BLOCK=.*|BLOCK=${BOOT_DEVICE};|" \
    -e 's|^IS_SLOT_DEVICE=.*|IS_SLOT_DEVICE=auto;|' \
    -e 's|^RAMDISK_COMPRESSION=.*|RAMDISK_COMPRESSION=auto;|' \
    -e 's|^PATCH_VBMETA_FLAG=.*|PATCH_VBMETA_FLAG=auto;|' \
    anykernel.sh

if ! grep -q '^NO_MAGISK_CHECK=' anykernel.sh; then
    if ! grep -q '^\. tools/ak3-core\.sh;' anykernel.sh; then
        echo "ERROR: cannot find the '. tools/ak3-core.sh;' anchor; not editing NO_MAGISK_CHECK." >&2
        exit 1
    fi
    # Current AnyKernel3 reads uppercase NO_MAGISK_CHECK. The Coconutat
    # template's old lowercase alias is not present in upstream 41f04bdb.
    sed -i '/^\. tools\/ak3-core\.sh;/i NO_MAGISK_CHECK=1;' anykernel.sh
fi

# osm0sis' master template still carries the old tuna example after the
# properties block (init.rc/init.tuna.rc/fstab.tuna edits). Those commands
# are not valid for polaris. Replace ONLY the boot-install example with the
# generic unpack -> repack/flash sequence; keep the verified header, properties
# and ak3-core source line intact.
if ! grep -Fxq '# boot install' anykernel.sh; then
    echo "ERROR: cannot find '# boot install' anchor in the AnyKernel3 example." >&2
    exit 1
fi
if ! awk '
    /^# boot install$/ {
        print "# boot install"
        print "dump_boot; # unpack boot image and ramdisk via ak3-core.sh"
        print "write_boot; # repack boot image and flash BLOCK"
        print "## end boot install"
        printed=1
        exit
    }
    { print }
    END {
        if (!printed) exit 42
    }
' anykernel.sh > anykernel.sh.minimal; then
    rm -f -- anykernel.sh.minimal
    echo "ERROR: failed to replace the upstream tuna example in anykernel.sh." >&2
    exit 1
fi
mv -f -- anykernel.sh.minimal anykernel.sh

if grep -Eq 'init\.tuna|fstab\.tuna|patch_fstab|init_boot|vendor_boot' anykernel.sh; then
    echo "ERROR: device-specific example commands leaked into the polaris anykernel.sh." >&2
    exit 1
fi
if [[ "$(grep -c '^dump_boot;' anykernel.sh)" -ne 1 || "$(grep -c '^write_boot;' anykernel.sh)" -ne 1 ]]; then
    echo "ERROR: expected exactly one dump_boot and one write_boot call." >&2
    exit 1
fi

echo "[06] AnyKernel3 critical fields after modification:"
grep -iE '^(block|do\.devicecheck|IS_SLOT_DEVICE)=' anykernel.sh || true
grep -nE '^(device\.name[1-5]|NO_MAGISK_CHECK|kernel\.string|RAMDISK_COMPRESSION|PATCH_VBMETA_FLAG)=' anykernel.sh || true

echo "[06] Asserting final AnyKernel3 fields..."
required_lines=(
    "BLOCK=${BOOT_DEVICE};"
    "IS_SLOT_DEVICE=auto;"
    "do.devicecheck=1"
    "do.modules=0"
    "do.systemless=1"
    "do.cleanup=1"
    "do.cleanuponabort=0"
    "device.name1=polaris"
    "device.name2="
    "device.name3="
    "device.name4="
    "device.name5="
    "NO_MAGISK_CHECK=1;"
)
for line in "${required_lines[@]}"; do
    if ! grep -Fxq "$line" anykernel.sh; then
        echo "ERROR: anykernel.sh missing exact required line: $line" >&2
        exit 1
    fi
done

if [[ "$(grep -ic '^block=' anykernel.sh)" -ne 1 ]]; then
    echo "ERROR: expected exactly one active BLOCK= assignment after edit." >&2
    exit 1
fi

echo "[06] Copying kernel image and packaging fixed-name flashable ZIP..."
cp -- "$IMAGE" "$AK_DIR/Image.gz-dtb"
chmod 0644 "$AK_DIR/Image.gz-dtb"
cmp -s "$IMAGE" "$AK_DIR/Image.gz-dtb" || { echo "ERROR: copied kernel image differs from build output." >&2; exit 1; }
test -s "$AK_DIR/Image.gz-dtb" || { echo "ERROR: copied Image.gz-dtb is empty." >&2; exit 1; }

rm -rf -- "$DIST_DIR"
mkdir -p -- "$DIST_DIR"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"

zip_items=(anykernel.sh Image.gz-dtb META-INF modules patch ramdisk tools LICENSE)
for item in "${zip_items[@]}"; do
    test -e "$AK_DIR/$item" || { echo "ERROR: required AnyKernel3 payload item missing: $item" >&2; exit 1; }
done
( zip -r9 "$ZIP_PATH" "${zip_items[@]}" >/dev/null )

test -s "$ZIP_PATH" || { echo "ERROR: ZIP was not created: $ZIP_PATH" >&2; exit 1; }
unzip -t "$ZIP_PATH" >/dev/null || { echo "ERROR: ZIP integrity test failed." >&2; exit 1; }

entries="$(unzip -Z1 "$ZIP_PATH")"
required_entries=(
    "anykernel.sh"
    "Image.gz-dtb"
    "META-INF/com/google/android/update-binary"
    "META-INF/com/google/android/updater-script"
    "tools/ak3-core.sh"
    "tools/magiskboot"
)
for entry in "${required_entries[@]}"; do
    if ! grep -Fxq "$entry" <<< "$entries"; then
        echo "ERROR: required entry missing from ZIP: $entry" >&2
        exit 1
    fi
done

(
    cd "$DIST_DIR"
    sha256sum "$ZIP_NAME" > "${ZIP_NAME}.sha256"
)

echo "[06] AnyKernel3 package created:"
ls -lh "$ZIP_PATH"
cat "$DIST_DIR/${ZIP_NAME}.sha256"
echo "[06] Final critical fields recorded inside archive's anykernel.sh:"
grep -iE '^(block|do\.devicecheck|IS_SLOT_DEVICE|device\.name[1-5]|NO_MAGISK_CHECK)=' anykernel.sh || true
echo "[06] Packaging completed successfully."
