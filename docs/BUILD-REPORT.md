# Polaris LineageOS 22.2 Kernel — CNB Build Report

## Result

- **GitHub project:** https://github.com/qjjer/polaris-kernel-cnb
- **GitHub release:** https://github.com/qjjer/polaris-kernel-cnb/releases/tag/v1.0.0-polaris
- **Build result:** SUCCESS (all pipeline stages succeeded)
- **Kernel:** Xiaomi MIX 2S / polaris, LineageOS 22.2, Linux 4.9.337, non-GKI, arm64
- **Root integration:** SukiSU Nova `builtin-new` @ `5a3ec4145059ed2c4f22c70a16a28a616e104c33`
- **SUSFS:** v2.4.0 (Coconutat `48564b93909dd4345cfb88de6af037160c30ba79` donor, 4.9 port)
- **Kernel fork:** https://github.com/qjjer/android_kernel_xiaomi_sdm845
- **Kernel branch:** `polaris-sukisu-nova-susfs`
- **Kernel branch commit:** `7663113dde0cba83874a0bf2d2cd7724ea735438`
- **CNB config repo:** https://cnb.cool/qjjer/polaris-kernel-cnb
- **CNB config commit:** `41515ffcf56c8c6c03d3752d1e8bc73d791bdd58`
- **CNB pipeline/sn:** `cnb-2s6-1ka648hcs` (`cnb-2s6-1ka648hcs-001`)
- **Runner:** `ARCH=amd64, cpus=8, memory=16`
- **Pipeline duration:** 698,122 ms (about 11m 38s)
- **Build log:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/build/logs/cnb-2s6-1ka648hcs
- **Attachments page:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/commit/41515ffcf56c8c6c03d3752d1e8bc73d791bdd58?tab=attachments

## Artifact

- **File:** `polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip`
- **Size:** 19,436,474 bytes
- **SHA-256:** `91799eb954b4c974678165091bdca48281e53cdd89f44a7ab3a8a78ca5f552f9`
- **ZIP test:** passed (`zipfile.testzip()` returned `None`; 27 entries)
- **Kernel image inside:** `Image.gz-dtb`, 25,907,766 bytes
  - valid gzip payload followed by appended DTB data (first four DTB bytes `d0 0d fe ed`)
  - `Image.gz-dtb` SHA-256: `429d4a99952de2348bf1886879b2cc37dd4df01ecb8c037483024d8b0fd35ffc`

### Packaged `anykernel.sh` critical fields

```text
BLOCK=/dev/block/bootdevice/by-name/boot;
IS_SLOT_DEVICE=auto;
do.devicecheck=1
device.name1=polaris
NO_MAGISK_CHECK=1;
```

The upstream tuna/Galaxy Nexus example actions were removed; the packaged script uses only generic `dump_boot;` and `write_boot;`.

## Integration evidence from build

- `-- SukiSU-Nova: using SUSFS_INLINE_HOOK`
- `-- SUSFS_VERSION: v2.4.0`
- `CC drivers/kernelsu/ksu.o`
- `LD drivers/kernelsu/kernelsu.o`
- `LD drivers/kernelsu/built-in.o`
- `LD vmlinux`
- `OBJCOPY arch/arm64/boot/Image`
- `GZIP arch/arm64/boot/Image.gz`
- `CAT arch/arm64/boot/Image.gz-dtb`
- Build stage duration: 244,445 ms (about 4m 4s), exit code 0.

## Defconfig verification passed after `olddefconfig`

```text
CONFIG_ZSMALLOC=y
CONFIG_ZRAM=y
CONFIG_CRYPTO_LZ4=y
CONFIG_KSU=y
CONFIG_KSU_SUSFS=y
CONFIG_KSU_SUSFS_INLINE_HOOK=y
CONFIG_KSU_SUSFS_SUS_PATH=y
CONFIG_KSU_SUSFS_SUS_MOUNT=y
CONFIG_KSU_SUSFS_SUS_KSTAT=y
CONFIG_KSU_SUSFS_SPOOF_UNAME=y
CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
CONFIG_KSU_SUSFS_SUS_MAP=y
CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y
CONFIG_KSU_SUSFS_ENABLE_LOG is not set
CONFIG_KALLSYMS_ALL=y
CONFIG_SECURITY_SELINUX=y
```

Default LZ4 is implemented by the fork source change `drivers/block/zram/zram_drv.c:43`
(`default_compressor = "lz4";`); 4.9 has no `CONFIG_ZRAM_DEF_COMP_LZ4` Kconfig symbol.
The build-time validation checked both the final `.config` and the source default.

## Secrets

`qjjer/cnb-secrets` was initialized with an empty `secrets.yml` (no secret values).
The pipeline currently uses only CNB's platform-provided `CNB_TOKEN`. Add any real
secret values later through the CNB Web UI.

## Device validation status

- **User confirmed successful OrangeFox flashing and boot on a physical polaris device (2026-12-19).**
- The build, ZIP integrity, SHA-256, packaged AnyKernel3 fields, and SukiSU/SUSFS compile-time integration are verified above.
- Detailed runtime sub-checks (SukiSU Nova manager root grant, each individual SUSFS feature toggle, and the live `/sys/block/zram0/comp_algorithm` output) were not individually recorded, and long-term stability was not separately tested.
