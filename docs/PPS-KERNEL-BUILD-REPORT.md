# Polaris PPS 9V Auto-PDO Kernel Variant — CNB Build Report

## Result

- **Build result:** SUCCESS (all pipeline stages succeeded)
- **Device:** Xiaomi MIX 2S / `polaris`, LineageOS 22.2, Linux 4.9.337, arm64, non-GKI
- **Purpose:** experimental PPS 9V + fixed-9V **automatic PDO selection** so no userspace module is needed
- **Kernel fork:** https://github.com/qjjer/android_kernel_xiaomi_sdm845
- **Kernel branch:** `polaris-sukisu-nova-pps`
- **Kernel tip commit:** `3909d6d0c7dc99d540dc751164322b1ddc0bb96f`
  - parent: `0194f9f21c970be71580eb93748bec3b7dd73457`
  - base (original SukiSU Nova + SUSFS kernel): `7663113dde0cba83874a0bf2d2cd7724ea735438`
- **GitHub release:** https://github.com/qjjer/polaris-kernel-cnb/releases/tag/v1.1.0-polaris-pps
- **CNB config repo:** https://cnb.cool/qjjer/polaris-kernel-cnb
- **CNB config commit:** `c23ebbd0d665143d57ac3514f91ea22a825bacbb`
- **CNB build/sn:** `cnb-pmk-1ka8qmkek` (pipeline `cnb-pmk-1ka8qmkek-001`)
- **Pipeline duration:** 597,284 ms (about 9m 57s)
- **Build log:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/build/logs/cnb-pmk-1ka8qmkek
- **Attachments page:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/commit/c23ebbd0d665143d57ac3514f91ea22a825bacbb?tab=attachments

## Kernel changes (`drivers/usb/pd/policy_engine.c` only)

Two commits on `polaris-sukisu-nova-pps`:

1. **`0194f9f21c97` — raise PPS APDO ceiling to 9V**
   ```c
   -#define MAX_ALLOWED_APDO_UV    5800000
   +#define MAX_ALLOWED_APDO_UV    9000000
   ```
   The existing `limit_pd_vbus` clamp still enforces DTS
   `mi,pd_vbus_max_limit = <9000000>`.

2. **`3909d6d0c7dc` — auto-select fixed 9V or PPS 9V/2A**
   A new `pd_polaris_auto_select_pdo()` runs in
   `PE_SNK_EVALUATE_CAPABILITY` right after `pd_eval_src_caps()` and before
   the initial Request is sent:
   - choose the highest **fixed PDO** between 5V and 9V (CUKTECH 10 Ultra
     C1/C2/C3: PDO2 = 9V/3A), highest current on ties;
   - otherwise choose the first suitable **PPS APDO** and request 9V/2A;
   - otherwise keep the original 5V default.

   This makes the variant usable **without Polaris PDCharge** (userspace
   module attempt did not resolve the charger handshake for the tester).
   Fixed PDOs are still capped at 9V; PMI8998/SMB1355 charging configuration,
   QC3 thermal tables, SukiSU/SUSFS and the rest of the kernel are unchanged.

Relative to official baseline `b6fde6a2f450`: 29 files changed,
+4802 / -9 (original 7663113 kernel: 28 files, +4707 / -5).

## Artifact

- **File:** `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps.zip`
- **Size:** 19,437,320 bytes
- **SHA-256:** `903d6f9579e58cf0b296dcb32dc24e8a404e3175aad0163069de20133fba279f`
- **ZIP test:** passed (`zipfile.testzip()` → `None`; 27 entries)
- **Kernel image inside:** `Image.gz-dtb`, 25,909,229 bytes
  - SHA-256: `6a00b04d978dd424695bf6561f91820b5b05fadfeb2d3e74bd62aa61cddec36c`
  - Verified the decompressed image contains the strings
    `Polaris auto PDO: fixed PDO`, `Polaris auto PDO: PPS PDO`, and
    `Polaris auto PDO: no fixed`, confirming the auto-selection code was compiled in.
- **Packaged `anykernel.sh`:** 1,033 bytes, SHA-256
  `bb6e4fc892d6e00c8c39ebb4afaab48e428f867b95f85ba1cc423405c5d37dfb`
  - `device.name1=polaris`
  - `BLOCK=/dev/block/bootdevice/by-name/boot`
  - `do.devicecheck=1`

CNB stage statuses: prepare, stage-0..stage-7, beforeEnd, end = success
(debugDetection skipped).

## Use

1. Back up the current `boot` partition in OrangeFox first.
2. **Disable/uninstall Polaris PDCharge or any other PD controller** (it is not
   needed; auto selection runs in the kernel initial Request path).
3. Flash `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps.zip`.
4. Reboot; plug CUKTECH 10 Ultra into a USB-C port.
5. Check the kernel log for the choice:
   ```bash
   su -c 'dmesg | grep -i "Polaris auto PDO"'
   ```
   Expected one of:
   - `Polaris auto PDO: fixed PDO2 9000 mV/3000 mA`
   - `Polaris auto PDO: PPS PDO6 9000 mV/2000 mA`
   - `Polaris auto PDO: no fixed/PPS 9V option, keeping 5V default`
   Then inspect `/sys/class/power_supply/usb/voltage_now` and
   `/sys/class/power_supply/battery/current_now` (or the charger screen) to
   see whether the charger actually sustains 9V / charging current.
6. If the charger still drops to 5V/0, the charger/PHY is rejecting the
   contract; restore the previous boot backup and use the USB-A QC3 port.

> **Important:** this is experimental kernel code. It changes the initial PD
> request for any charger that advertises a fixed PDO between 5V and 9V or a
> PPS APDO. On a non-PD/QC charger it does nothing. MIX 2S is officially rated
> for QC3.0 18W; do not expect CUKTECH's 100W/120W modes. If the phone/charger
> misbehaves, restore the v1.0.0 boot backup.
