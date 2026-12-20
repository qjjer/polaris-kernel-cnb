# Polaris PPS 9V Auto-PDO Kernel Variant — CNB Build Report (2A fixed-PDO operating current)

## Result

- **Build result:** SUCCESS (all pipeline stages succeeded)
- **Device:** Xiaomi MIX 2S / `polaris`, LineageOS 22.2, Linux 4.9.337, arm64, non-GKI
- **Purpose:** experimental PPS 9V + fixed-9V **automatic PDO selection**, now requesting 9V/2A operating current to avoid charger/protection resets seen at 9V/3A
- **Kernel fork:** https://github.com/qjjer/android_kernel_xiaomi_sdm845
- **Kernel branch:** `polaris-sukisu-nova-pps`
- **Kernel tip commit:** `f28ddee7fc6d9b4d34efe628677804c71ea83035`
  - parent: `3909d6d0c7dc99d540dc751164322b1ddc0bb96f`
  - parent: `0194f9f21c970be71580eb93748bec3b7dd73457`
  - base original SukiSU Nova + SUSFS kernel: `7663113dde0cba83874a0bf2d2cd7724ea735438`
- **GitHub release:** https://github.com/qjjer/polaris-kernel-cnb/releases/tag/v1.2.0-polaris-pps-2a
- **CNB config commit:** `a0d2277a974d8e56c448fc3f2fa6b4643dd584fe`
- **CNB build/sn:** `cnb-rs9-1ka8ut83b` (pipeline `cnb-rs9-1ka8ut83b-001`)
- **Pipeline duration:** 657,821 ms (about 10m 58s)
- **Build log:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/build/logs/cnb-rs9-1ka8ut83b
- **Attachments page:** https://cnb.cool/qjjer/polaris-kernel-cnb/-/commit/a0d2277a974d8e56c448fc3f2fa6b4643dd584fe?tab=attachments

## Why a 2A build

The previous auto build (`3909d6d0c7dc`, asset SHA-256 `903d6f95…`) was flashed and tested on the phone. It **did** select the fixed 9V PDO and the charger accepted a contract:

```text
usbpd usbpd0: Polaris auto PDO: fixed PDO2 9000 mV/3 mA   (log cosmetic bug; RDO was 3000 mA)
rdo_h: Obj Pos:2, Operating Current:3000 (mA), Max Current:3000 (mA)
usb/voltage_now: 8730468 → 8789062 (about 8.73–8.79 V)
```

But while at 9V the battery was **discharging**:

```text
battery/current_now: -1054686 → -902343 (about -0.9 to -1.05 A)
```

and the auto message repeated at 56s, 82s, 214s, 253s, 272s, 340s, 349s, 369s, 389s, then the contract dropped to `Obj Pos:0`, `usb/voltage_now=4980468` (~4.98V), `battery/current_now=-128417`. This pattern suggests the charger/input path is resetting or protecting when asked for the full 3A on the fixed 9V PDO. MIX 2S is rated for QC3.0 18W (9V/2A).

## Kernel changes (`drivers/usb/pd/policy_engine.c` only)

Three commits on `polaris-sukisu-nova-pps`:

1. **`0194f9f21c97` — raise PPS APDO ceiling to 9V**
   ```c
   -#define MAX_ALLOWED_APDO_UV    5800000
   +#define MAX_ALLOWED_APDO_UV    9000000
   ```
   The existing `limit_pd_vbus` clamp still enforces DTS `mi,pd_vbus_max_limit = <9000000>`.

2. **`3909d6d0c7dc` — auto-select fixed 9V or PPS 9V/2A**
   `pd_polaris_auto_select_pdo()` runs in `PE_SNK_EVALUATE_CAPABILITY` after `pd_eval_src_caps()` and before the initial Request:
   - highest fixed PDO between 5V and 9V (CUKTECH 10 Ultra C1/C2/C3: PDO2 = 9V/3A);
   - else first suitable PPS APDO at 9V/2A;
   - else original 5V default.

3. **`f28ddee7fc6d` — fixed-PDO operating current 2A**
   - `pd_select_pdo()` fixed branch now honors `ua > 0` as a lower operating current:
     `if (ua > 0 && ua < curr * 1000) curr = ua / 1000;`
     The RDO Max Current remains the PDO maximum (3A); only Operating Current is 2A.
   - Auto fixed path calls `pd_select_pdo(pd, best, 0, 2000000)` → **9V, 2A operating, 3A max**.
   - Auto PPS path unchanged: **9V/2A**.
   - Cosmetic log fix: fixed log now prints the PDO max current as `3000 mA`, and adds `(operating 2000 mA)`:
     `Polaris auto PDO: fixed PDO2 9000 mV/3000 mA (operating 2000 mA)`.
   - Userspace `select_pdo` with the old 2-argument form (`ua=0`) keeps original max-current behavior.

PMI8998/SMB1355 charging configuration, QC3 thermal tables, SukiSU/SUSFS, ZRAM default LZ4 and the rest of the kernel are unchanged.

Relative to official baseline `b6fde6a2f450`: 29 files changed, +4810 / -9.

## Artifact

- **File:** `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps-2a-gf28ddee.zip`
  (same bytes as `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps.zip`)
- **Size:** 19,435,345 bytes
- **SHA-256:** `8bef0a2f069bde54dbe1b4d24cadc0c5a233450a18797dd7aa81f2e6de211aa8`
- **ZIP test:** passed (`zipfile.testzip()` → `None`; 27 entries)
- **Kernel image inside:** `Image.gz-dtb`, 25,908,552 bytes
  - SHA-256: `5a9d95fd2b1012cef7f8791397802a03a231b1b73330e382a342b5ee8938f8ee`
  - Embedded version string:
    `Linux version 4.9.337-perf-gf28ddee7fc6d-dirty (qjjer@cnb) ... #1 SMP PREEMPT Sun Dec 20 05:37:57 Asia 2026`
  - Verified decompressed image contains `gf28ddee7fc6d`, `Polaris auto PDO: fixed PDO`,
    `Polaris auto PDO: PPS PDO`, and `operating %d mA`.
- **Packaged `anykernel.sh`:** 1,033 bytes, SHA-256
  `bb6e4fc892d6e00c8c39ebb4afaab48e428f867b95f85ba1cc423405c5d37dfb`
  - `device.name1=polaris`; `BLOCK=/dev/block/bootdevice/by-name/boot`; `do.devicecheck=1`

CNB stage statuses: prepare, stage-0..stage-7, beforeEnd, end = success (debugDetection skipped).

## Previous builds (for traceability)

| Build | Kernel commit | ZIP size | ZIP SHA-256 | Notes |
|---|---|---|---:|---|
| `cnb-6us-1ka8poj4a` | `0194f9f21c97` | 19,435,842 | `286e4a6dba598de25e31b2b4573516dbe222353e4da52a7553aa82e725cd2961` | cap-only, no auto selection; **not** the auto kernel |
| `cnb-pmk-1ka8qmkek` | `3909d6d0c7dc` | 19,437,320 | `903d6f9579e58cf0b296dcb32dc24e8a404e3175aad0163069de20133fba279f` | auto fixed 9V/3A; tested: contract succeeded but battery current negative and PD renegotiated |
| `cnb-rs9-1ka8ut83b` | `f28ddee7fc6d` | 19,435,345 | `8bef0a2f069bde54dbe1b4d24cadc0c5a233450a18797dd7aa81f2e6de211aa8` | **current recommended** 9V/2A operating current |

## Use

1. Back up current `boot` in OrangeFox.
2. Disable/uninstall Polaris PDCharge and any other PD controller module — not needed.
3. Flash `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps-2a-gf28ddee.zip`.
4. Reboot and verify the running kernel:
   ```bash
   cat /proc/version
   ```
   Must contain `gf28ddee7fc6d` and `Sun Dec 20 05:37:57 Asia 2026`.
5. Plug CUKTECH 10 Ultra into a USB-C port while keeping the charger connected, then:
   ```bash
   su
   dmesg | grep -i "Polaris auto PDO"
   cat /sys/class/usbpd/usbpd0/rdo_h
   cat /sys/class/power_supply/usb/voltage_now
   cat /sys/class/power_supply/battery/current_now
   ```
   Expected:
   - `Polaris auto PDO: fixed PDO2 9000 mV/3000 mA (operating 2000 mA)`
   - `rdo_h`: `Obj Pos:2`, `Operating Current:2000 (mA)`, `Max Current:3000 (mA)`
   - `usb/voltage_now` ≈ 9V
   - `battery/current_now` positive (charging) and ideally around/above 1A; battery percentage rising.

## If 2A still fails

Collect while the charger is connected (before unplugging):

```bash
cat /sys/class/power_supply/battery/status
cat /sys/class/power_supply/battery/capacity
cat /sys/class/power_supply/battery/temperature
cat /sys/class/power_supply/battery/charging_enabled
cat /sys/class/power_supply/usb/online
cat /sys/class/power_supply/usb/real_type
cat /sys/class/power_supply/usb/pd_active
cat /sys/class/power_supply/usb/current_max
cat /sys/class/power_supply/usb/input_current_settled
cat /sys/class/power_supply/usb/input_current_now
dmesg | grep -iE 'smb2|smblib|charg|jeita|thermal|aicl|over|error|fail' | tail -80
```

A negative `battery/current_now` with `battery/status` = Not charging/Discharging, or `charging_enabled=0`, points to charge-path/JEITA/battery-full rather than PD negotiation. If the charger display shows 0W or resets, it is charger/cable protection. In either case, restore the `v1.0.0` boot backup and use the USB-A QC3 port (9V/2A), the MIX 2S's officially supported fast-charge path.

> Experimental, not guaranteed to fix charging. This only changes PD request policy; it cannot override charger protection or repair a battery/charge path. Do not expect 100W/120W; 9V is the enforced DTS limit and 18W is the official rating.
