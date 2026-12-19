# CNB 构建日志摘录 — `cnb-2s6-1ka648hcs`

本文件是 2026-12-19 实际 CNB 成功构建的关键日志摘录，供快速审计；完整日志在 CNB：

- 构建页：https://cnb.cool/qjjer/polaris-kernel-cnb/-/build/logs/cnb-2s6-1ka648hcs
- 配置仓库：`qjjer/polaris-kernel-cnb`，提交 `41515ffcf56c8c6c03d3752d1e8bc73d791bdd58`
- 流水线：`cnb-2s6-1ka648hcs-001`
- 结果：`success`，总时长 `698122 ms`，约 `1.55` 核时
- Runner 标签：`ARCH=amd64, cpus=8, memory=16`

## 阶段状态

数据取自 CNB `build/status` API：

| 阶段 ID | 名称 | 状态 | 耗时 |
|---|---|---|---:|
| `prepare` | Prepare | success | 3,343 ms |
| `stage-0` | 00 install build dependencies | success | 76,238 ms |
| `stage-1` | 01 sync polaris kernel source | success | 59,481 ms |
| `stage-2` | 02 sync Clang and AnyKernel3 | success | 295,954 ms |
| `stage-3` | 03 wire pinned SukiSU Nova builtin-new | success | 1,389 ms |
| `stage-4` | 04 prepare and verify defconfig | success | 7,245 ms |
| `stage-5` | 05 build kernel Image.gz-dtb | success | 244,444 ms |
| `stage-6` | 06 package AnyKernel3 for OrangeFox | success | 4,351 ms |
| `stage-7` | upload ZIP + checksum | success | 4,980 ms |
| `beforeEnd` | BeforeEnd | success | 658 ms |
| `end` | End | success | 626 ms |

## 01 内核源码同步

```text
[01] Kernel source: https://github.com/qjjer/android_kernel_xiaomi_sdm845.git
[01] Branch: polaris-sukisu-nova-susfs
[01] Target commit: 7663113dde0cba83874a0bf2d2cd7724ea735438
[01] Cloning fork (attempt 1/3)...
7663113dde0cba83874a0bf2d2cd7724ea735438 susfs: add 4.9 inline hooks for SukiSU Nova builtin-new
[01] Checking baseline version and required port markers...
[01] Kernel source verified at 7663113dde0cba83874a0bf2d2cd7724ea735438.
```

## 02 工具链与 AnyKernel3

```text
[02] Clang version:
Android (13290119, +pgo, +bolt, +lto, +mlgo, based on r547379) clang version 20.0.0
Target: x86_64-unknown-linux-gnu
[02] LLD version:
LLD 20.0.0 (compatible with GNU linkers)
[02] Preparing AnyKernel3 at pinned commit 41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1
[02] Toolchain and AnyKernel3 are ready.
```

## 03 SukiSU Nova 接线

```text
[03] Wiring SukiSU Nova builtin-new @ 5a3ec4145059ed2c4f22c70a16a28a616e104c33
[03] Cloning SukiSU-Nova builtin-new (attempt 1/3)...
[03] Creating drivers/kernelsu symlink...
[03] Adding KSU entries to drivers/Makefile and drivers/Kconfig...
[03] Verifying Nova Kconfig symbols required by the build fragment...
[03] SukiSU Nova commit: 5a3ec4145059ed2c4f22c70a16a28a616e104c33
[03] drivers/kernelsu -> ../KernelSU/kernel
[03] SukiSU Nova wired successfully.
```

## 04 配置校验

```text
[04] Generating base config: vendor/xiaomi/mi845_defconfig
[04] Merging polaris.config and SukiSU/ZRAM fragment...
[04] Running olddefconfig to resolve all dependencies...
[04] ZRAM-related .config values:
CONFIG_ZSMALLOC=y
CONFIG_ZRAM=y
CONFIG_CRYPTO_LZ4=y
[04] Required config checks:
  OK   CONFIG_KSU=y
  OK   CONFIG_KSU_SUSFS=y
  OK   CONFIG_KSU_SUSFS_INLINE_HOOK=y
  OK   CONFIG_KSU_SUSFS_SUS_PATH=y
  OK   CONFIG_KSU_SUSFS_SUS_MOUNT=y
  OK   CONFIG_KSU_SUSFS_SUS_KSTAT=y
  OK   CONFIG_KSU_SUSFS_SPOOF_UNAME=y
  OK   CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
  OK   CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
  OK   CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
  OK   CONFIG_KSU_SUSFS_SUS_MAP=y
  OK   CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y
  OK   CONFIG_ZRAM=y
  OK   CONFIG_CRYPTO_LZ4=y
  OK   CONFIG_ZSMALLOC=y
  OK   CONFIG_KALLSYMS_ALL=y
  OK   CONFIG_SECURITY_SELINUX=y
  OK   CONFIG_KSU_SUSFS_ENABLE_LOG is not y
[04] Source-level default-LZ4 checks:
  OK   zram_drv.c default_compressor = "lz4"; zcomp.c registers "lz4"
[04] Defconfig and ZRAM default-LZ4 validation passed.
```

## 05 内核构建关键行

```text
-- KDIR:
-- MDIR: /workspace/work/kernel/KernelSU/kernel
-- SukiSU-Nova version: 30007 [v3.0.0-5a3ec414@builtin-new]
-- KERNEL_VERSION: 4.9
-- KERNEL_TYPE: Non-GKI
-- SukiSU-Nova: using SUSFS_INLINE_HOOK
-- KPM is disabled
-- KernelSU Manager package name: com.sukisu.nova
-- KernelSU Manager signature size: 0x35c
-- KernelSU Manager signature hash: 947ae944f3de4ed4c21a7e4f7953ecf351bfa2b36239da37a34111ad29993eef
-- KernelSU/compat: iterate_dir found!
-- KernelSU/compat: f_op->read_iter found!

-- SUSFS_VERSION: v2.4.0
  CC      drivers/kernelsu/ksu.o
  LD      drivers/kernelsu/kernelsu.o
  LD      drivers/kernelsu/built-in.o
...
  MODPOST vmlinux.o
  KSYM    .tmp_kallsyms1.o
  KSYM    .tmp_kallsyms2.o
  LD      vmlinux
  SORTEX  vmlinux
  SYSMAP  System.map
  OBJCOPY arch/arm64/boot/Image
...
  GZIP    arch/arm64/boot/Image.gz
  CAT     arch/arm64/boot/Image.gz-dtb
make[1]: Leaving directory '/workspace/work/out'
[05] Verifying freshly produced kernel image...
  OK   /workspace/work/out/arch/arm64/boot/Image.gz-dtb (25907766 bytes)
/workspace/work/out/arch/arm64/boot/Image.gz-dtb: gzip compressed data, max compression, from Unix
[05] Kernel build completed successfully.
Finished, code: 0, duration: 4m 4s
```

## 06 打包与 AnyKernel3 回显

```text
[06] AnyKernel3 template fields before modification:
7:kernel.string=ExampleKernel by osm0sis @ xda-developers
8:do.devicecheck=1
13:device.name1=maguro
14:device.name2=toro
15:device.name3=toroplus
16:device.name4=tuna
17:device.name5=
32:BLOCK=/dev/block/platform/omap/omap_hsmmc.0/by-name/boot;
33:IS_SLOT_DEVICE=0;
[06] Explicitly setting polaris boot device and AnyKernel3 properties...
[06] AnyKernel3 critical fields after modification:
do.devicecheck=1
BLOCK=/dev/block/bootdevice/by-name/boot;
IS_SLOT_DEVICE=auto;
7:kernel.string=Polaris LineageOS 22.2 Kernel (SukiSU Nova + SUSFS)
13:device.name1=polaris
14:device.name2=
15:device.name3=
16:device.name4=
17:device.name5=
34:RAMDISK_COMPRESSION=auto;
35:PATCH_VBMETA_FLAG=auto;
38:NO_MAGISK_CHECK=1;
[06] Asserting final AnyKernel3 fields...
[06] Copying kernel image and packaging fixed-name flashable ZIP...
[06] AnyKernel3 package created:
-rw-r--r-- 1 root root 19M Dec 19 03:18 /workspace/work/dist/polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip
91799eb954b4c974678165091bdca48281e53cdd89f44a7ab3a8a78ca5f552f9  polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip
[06] Final critical fields recorded inside archive's anykernel.sh:
do.devicecheck=1
device.name1=polaris
device.name2=
device.name3=
device.name4=
device.name5=
BLOCK=/dev/block/bootdevice/by-name/boot;
IS_SLOT_DEVICE=auto;
NO_MAGISK_CHECK=1;
[06] Packaging completed successfully.
Finished, code: 0, duration: 4.3s
```

## 07 附件上传

```text
file_from:  [
  { path: 'work/dist/polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip', ttl: 0 },
  { path: 'work/dist/polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip.sha256', ttl: 0 }
]
work/dist/polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip：上传成功
work/dist/polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip.sha256：上传成功
附件地址：https://cnb.cool/qjjer/polaris-kernel-cnb/-/commit/41515ffcf56c8c6c03d3752d1e8bc73d791bdd58?tab=attachments
Finished, code: 0
```

## 下载后独立校验

下载得到的两个附件已用 Python `zipfile` / `hashlib` 复核：

```text
ZIP size:       19,436,474 bytes
ZIP sha256:     91799eb954b4c974678165091bdca48281e53cdd89f44a7ab3a8a78ca5f552f9
CNB metadata:   91799eb954b4c974678165091bdca48281e53cdd89f44a7ab3a8a78ca5f552f9  (match)
zipfile.testzip(): None
entries:        27
Image.gz-dtb:   25,907,766 bytes
Image sha256:   429d4a99952de2348bf1886879b2cc37dd4df01ecb8c037483024d8b0fd35ffc
```

ZIP 内的 `Image.gz-dtb` 解压验证：gzip 载荷有效，后接 `d0 0d fe ed`（FDT/DTB）magic，符合 appended-DTB 内核镜像格式。
