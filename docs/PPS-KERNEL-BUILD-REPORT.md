# Polaris PPS 9V Kernel Variant — CNB Build Report

## Result

- **Build result:** SUCCESS (all pipeline stages succeeded)
- **Device:** Xiaomi MIX 2S / `polaris`, LineageOS 22.2, Linux 4.9.337, arm64, non-GKI
- **Purpose:** experimental PPS 9V support for use with Polaris PDCharge
- **Kernel fork:** https://github.com/qjjer/android_kernel_xiaomi_sdm845
- **Kernel branch:** `polaris-sukisu-nova-pps`
- **Kernel commit:** `0194f9f21c970be71580eb93748bec3b7dd73457`
  - parent: `7663113dde0cba83874a0bf2d2cd7724ea735438` (original SukiSU Nova + SUSFS kernel)
- **GitHub release:** https://github.com/qjjer/polaris-kernel-cnb/releases/tag/v1.1.0-polaris-pps
- **CNB config repo:** https://cnb.cool/qjjer/polaris-kernel-cnb
- **CNB config commit:** `cff9964bfd0a1b37ae08606042265b67d3211f57`
- **CNB build/sn:** `cnb-6us-1ka8poj4a` (pipeline `cnb-6us-1ka8poj4a-001`)
- **Pipeline duration:** 613,815 ms (about 10m 14s)
- **Build log:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/build/logs/cnb-6us-1ka8poj4a
- **Attachments page:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/commit/cff9964bfd0a1b37ae08606042265b67d3211f57?tab=attachments

## Kernel change

Only `drivers/usb/pd/policy_engine.c` is changed relative to the original
`7663113` kernel (one commit, `0194f9f21c97`):

```c
/* add for limit APDO voltage to maxium 5800mV for better efficiency */
#define MAX_ALLOWED_APDO_UV    5800000
```

became:

```c
/*
 * Polaris PPS kernel variant: allow PPS APDO requests up to the 9V PD VBUS
 * limit configured for polaris (mi,pd_vbus_max_limit = <9000000>).
 * The limit_pd_vbus clamp in pd_select_pdo() still enforces that 9V ceiling.
 */
#define MAX_ALLOWED_APDO_UV    9000000
```

The comment in `pd_select_pdo()` was updated to match. The existing
`pd->limit_pd_vbus && uv > pd->pd_vbus_max_limit` clamp still limits PD VBUS
to 9V from DTS, so fixed PDOs and PPS are both capped at 9V. Fixed PDO handling,
PMI8998/SMB1355 charger configuration, QC3 thermal tables, and SukiSU/SUSFS
are unchanged.

Relative to official baseline `b6fde6a2f450`: 29 files changed,
+4715 / -9 (original SUSFS/ZRAM branch: 28 files, +4707 / -5).

## Artifact

- **File:** `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps.zip`
- **Size:** 19,435,842 bytes
- **SHA-256:** `286e4a6dba598de25e31b2b4573516dbe222353e4da52a7553aa82e725cd2961`
- **ZIP test:** passed (`zipfile.testzip()` → `None`; 27 entries)
- **Kernel image inside:** `Image.gz-dtb`, 25,908,981 bytes
  - SHA-256: `e50a870cc9bf6ecab4eba312d5df5bfda6e6f84529b6d0c45c426f464cfd33f7`
- **Packaged `anykernel.sh`:** 1,033 bytes, SHA-256
  `bb6e4fc892d6e00c8c39ebb4afaab48e428f867b95f85ba1cc423405c5d37dfb`
  - `device.name1=polaris`
  - `BLOCK=/dev/block/bootdevice/by-name/boot`
  - `do.devicecheck=1`

CNB stage statuses: prepare, stage-0..stage-7, beforeEnd, end = success
(debugDetection skipped). Stage-5 compiled the kernel and stage-6 packaged the
AnyKernel3 ZIP.

## Use

1. Back up the current `boot` partition in OrangeFox first.
2. Flash `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps.zip`.
3. Install **Polaris PDCharge v0.1.1** (or newer) in SukiSU Manager.
4. For fixed 9V: default `MODE=fixed`, `PDO_INDEX=2` works on both kernels.
5. For PPS 9V/2A: set `MODE=pps`, `PDO_INDEX=6` (CUKTECH C1/C2) or `5` (C3),
   `PPS_UV=9000000`, `PPS_UA=2000000`; plug into the USB-C port and watch the
   PDCharge Action/status output.

> Experimental: this only raises the kernel's permitted PPS request voltage.
> It cannot force the charger to accept PPS or prevent a charger-side reset.
> MIX 2S officially supports QC3.0 18W; the CUKTECH USB-A QC3 port remains the
> most reliable fast-charging path. If the phone/charger misbehaves, restore
> the previous boot backup (the v1.0.0 kernel).
