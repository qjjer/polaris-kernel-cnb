# Xiaomi MIX 2S (polaris) — LineageOS 22.2 内核构建

**SukiSU Nova + SUSFS · Linux 4.9.337 · ZRAM 默认 LZ4 · 橙狐可刷 AnyKernel3 ZIP**

[![](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)

本仓库是小米 MIX 2S（`polaris`）LineageOS 22.2（Android 15）内核的 **CNB 云编译流水线、构建脚本、构建记录与发布产物**。只编译内核，不编译整棵系统镜像。

> 当前状态：CNB 流水线全部阶段成功；用户反馈真机橙狐刷入成功（2026-12-19）。

## 下载产物

**GitHub Release：** https://github.com/qjjer/polaris-kernel-cnb/releases/latest

| 产物 | 大小 | SHA-256 |
|---|---:|---|
| `polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip` | 19,436,474 bytes | `91799eb954b4c974678165091bdca48281e53cdd89f44a7ab3a8a78ca5f552f9` |
| `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps-2a-gf28ddee.zip`（**当前推荐**：9V/2A 自动选档） | 19,435,345 bytes | `8bef0a2f069bde54dbe1b4d24cadc0c5a233450a18797dd7aa81f2e6de211aa8` |
| `polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps.zip`（旧：9V/3A 自动选档） | 19,437,320 bytes | `903d6f9579e58cf0b296dcb32dc24e8a404e3175aad0163069de20133fba279f` |

下载后校验：

```bash
sha256sum -c polaris-lineage-22.2-kernel-sukisu-nova-susfs.zip.sha256
```

**刷入提醒：** 先用橙狐（OrangeFox）备份当前 `boot` 分区；ZIP 刷入的是 boot 分区内核。刷机风险自负。

## PPS 9V 内核变体（自动选档，不依赖模块）

在原 `v1.0.0` 内核基础上，分支 `polaris-sukisu-nova-pps` 增加了三个提交：

1. `0194f9f21c97`：把 `drivers/usb/pd/policy_engine.c` 的 `MAX_ALLOWED_APDO_UV` 从 5.8V 提高到 9V；
2. `3909d6d0c7dc`：在首次 `Source_Capabilities` 评估后自动选档——优先请求 **固定 9V PDO**（酷态科 CUKTECH 10 Ultra 的 C1/C2/C3 均是 PDO2=9V/3A）；若没有固定 9V，则请求第一个可用的 **PPS 9V/2A APDO**；否则保持 5V 默认。这样不需要用户态模块写 `select_pdo`。
3. `f28ddee7fc6d`：实测发现请求固定 PDO2 的 **3A** 时，`rdo_h` 显示 `Obj Pos:2 / Operating 3000mA / Max 3000mA`，`usb/voltage_now≈8.73–8.79V`，但 `battery/current_now` 为 **负值（约 -0.9～-1.05A，电池在放电）**，且内核 `Polaris auto PDO` 日志每 20–60 秒重复（充电头在反复重协商/保护），随后掉回 `Obj Pos:0`、4.98V。于是允许 `pd_select_pdo()` 对固定 PDO 使用较低的 operating current，自动选档改为请求 **9V/2A（18W，符合 MIX 2S 额定值；RDO 的 Max Current 仍为 3A）**。当前推荐此 2A 版本。

DTS 的 `mi,pd_vbus_max_limit = <9000000>` 仍把 PD VBUS 限在 9V；固定 PDO、SMB1355 并充、PMI8998 充电配置均未改动。**用户实测 PDCharge 模块无效，因此本变体把选档放进内核初始 Request 路径，直接刷内核测试即可，不必安装模块。**

- Release：https://github.com/qjjer/polaris-kernel-cnb/releases/tag/v1.2.0-polaris-pps-2a
- 构建：CNB `cnb-rs9-1ka8ut83b`，全部阶段成功（约 10 分 58 秒）；详见 `docs/PPS-KERNEL-BUILD-REPORT.md`
- 安装包：`polaris-lineage-22.2-kernel-sukisu-nova-susfs-pps-2a-gf28ddee.zip`；刷后 `/proc/version` 应含 `gf28ddee7fc6d`、日期 `Sun Dec 20 05:37:57 Asia 2026`；**无需安装 PDCharge 模块**。若之前装了 PDCharge，建议先停用以排除干扰。
- **实验性**：若充电头/PHY 仍拒绝，掉 5V 问题未必解决；MIX 2S 官方仅 QC3.0 18W，USB-A 口的 QC3 9V/2A 仍是最稳方案。

## 配套模块：Polaris NetFix

[Polaris NetFix v0.1.0](https://github.com/qjjer/polaris-kernel-cnb/releases/tag/netfix-v0.1.0) 是针对“重启后 WiFi 已连接但整机无互联网”的 SukiSU/KernelSU 诊断 + 分阶段自愈模块，源码见 [modules/polaris-netfix](modules/polaris-netfix/README.md)：

- 开机后若 WiFi 已连接但公网探针全部失败，先保存 `logcat`、`dmesg`、路由、`dumpsys wifi/connectivity`、模块列表等现场；
- 随后尝试 WiFi 开关，仍失败再尝试飞行模式开关；**不会自动重启设备**；
- 正常情况下不做任何操作；也可以点管理器里的 **Action** 手动触发；
- 这是临时自愈/诊断工具，不是已证实的根因修复；如果恢复失败，日志会保留在 `/data/adb/polaris-netfix/logs/` 供继续定位。

安装包：`polaris-netfix-v0.1.0.zip`（见对应 Release 资产）。

## 配套模块：Polaris SwapFile

[Polaris SwapFile v0.1.0](https://github.com/qjjer/polaris-kernel-cnb/releases/tag/swapfile-v0.1.0) 用 **swapfile + 回环设备（loop device）** 替代 ZRAM，在每次开机时自动创建/挂载并启用 swap，源码见 [modules/polaris-swapfile](modules/polaris-swapfile/README.md)：

- **Polaris ZRAM 已下架并从此仓库移除**：本机实测 ZRAM 会导致黑屏、重启和卡死，请不要再用；先卸载旧 ZRAM 模块并重启。
- 默认面向 **6+128 版本**：`/data/vendor/swap/swapfile`、`SWAPFILE_MB=4096`、`SWAPPINESS=100`、`SWAP_PRIORITY=100`；可改 2048/3072 或其它路径/大小；
- 流程：`fallocate` 创建文件（失败回退 `dd`）→ 找空闲 loop → `losetup /dev/block/loopN swapfile` → `mkswap /dev/block/loopN` → `swapon -p 100 /dev/block/loopN`；**不是直接对普通文件 `swapon`**；
- `service.sh` 在 late_start 自动执行，`boot-completed.sh` 重设 swappiness，**Action** 可立即应用并显示状态/失败日志；
- 这是内存扩展模块，不会修改 CPU/GPU 频点或温控阈值；swapfile 会占用真实存储空间并带来闪存写入。

安装包：`polaris-swapfile-v0.1.0.zip`（见对应 Release 资产）。

## 配套模块：Polaris PDCharge（实验性）

[Polaris PDCharge v0.1.1](https://github.com/qjjer/polaris-kernel-cnb/releases/tag/pdcharge-v0.1.1) 是针对“充电头 PD 握手后掉 5V”的 **实验性 PD/PPS 选档模块**，源码见 [modules/polaris-pdcharge](modules/polaris-pdcharge/README.md)。**用户实测该模块 v0.1.0 无效；现在推荐直接刷上面的自动选档内核，本模块仅保留作为观察/手动选档工具：**

- 不移植 FreePPS（FreePPS 依赖 MIUI/HyperOS 的 `qcom-battery/pd_verifed`、`xm_power` 私有节点，LineageOS 上不存在）；改用本内核已有的 `drivers/usb/pd/policy_engine.c` + `/sys/class/usbpd/usbpd0/select_pdo`；
- 默认 `MODE=fixed`、`PDO_INDEX=2`：对酷态科 10 Ultra 的 C1/C2/C3 请求 **固定 9V/3A PDO**；也可 `MODE=pps` + `PDO_INDEX=6` 请求 PPS 9V/2A（需搭配上面的 PPS 9V 内核变体；旧 v1.0.0 内核自动夹到 5.8V）；
- 会记录 `pdo_h`、`rdo_h`、`contract`、`voltage_now`；失败重试；`ENABLE=0` 可只观察不写；
- **不实现 PD/PPS 协议，不保证修复握手掉 5V**；MIX 2S 官方只标 QC3.0 18W，优先建议用酷态科 USB-A 口 QC3 9V/2A。

安装包：`polaris-pdcharge-v0.1.1.zip`（见对应 Release 资产）。

## 特性

- **设备**：Xiaomi MIX 2S，代号 `polaris`（sdm845）
- **ROM / 内核基线**：LineageOS 22.2，Linux 4.9.337（非 GKI）
- **Root**：SukiSU Nova `builtin-new`，版本 `v3.0.0-5a3ec414@builtin-new`
  - commit `5a3ec4145059ed2c4f22c70a16a28a616e104c33`
  - 使用 **inline hook** 方式接入 4.9 树，不使用 kprobes/tracepoint
- **SUSFS**：`v2.4.0`
  - 采用 Coconutat 4.9 分支的实际源码适配（供体 HEAD `48564b93909dd4345cfb88de6af037160c30ba79`）
  - `CONFIG_KSU_SUSFS_INLINE_HOOK=y`，并启用 SUS_PATH / SUS_MOUNT / SUS_KSTAT / SPOOF_UNAME / SPOOF_CMDLINE_OR_BOOTCONFIG / OPEN_REDIRECT / SUS_MAP / PRIORITY_UID_FILTER 等子选项
- **ZRAM 默认 LZ4**：4.9 源码没有 `CONFIG_ZRAM_DEF_COMP_LZ4` 符号，因此通过 fork 中的源码改动把 `zram_drv.c` 的 `default_compressor` 从 `"lzo"` 改为 `"lz4"`，并启用 `CONFIG_CRYPTO_LZ4=y`
- **产物**：AnyKernel3 格式 ZIP，可由橙狐恢复环境刷入
- **构建规格**：CNB Linux amd64，8 vCPU / 16 GiB，`make -j6`，Clang `r547379`（Clang 20.0.0 / LLD 20.0.0）

## 仓库结构

```text
.
├── .cnb.yml                       # CNB 主流水线（8 核 Ubuntu 22.04，7 个构建阶段 + 附件上传）
├── scripts/
│   ├── 00_install_deps.sh         # 安装 Ubuntu 构建依赖
│   ├── 01_sync_kernel_source.sh   # 克隆 fork 分支并校验目标提交/源码标记
│   ├── 02_sync_toolchain_anykernel.sh  # 下载 Clang，拉取固定版本 AnyKernel3
│   ├── 03_integrate_sukisu_nova.sh     # 固定 Nova builtin-new，接线 drivers/kernelsu
│   ├── 04_prepare_defconfig.sh    # mi845 + polaris + 集成片段，olddefconfig 后强校验
│   ├── 05_build_kernel.sh         # make -j6 编译并校验新生成的 Image.gz-dtb
│   ├── 06_package_anykernel3.sh   # 修改并校验 AnyKernel3 配置、打包、生成 sha256
│   └── patches/                   # 与 fork 三个内核提交等价的补丁（审计/重放用）
├── modules/polaris-netfix/        # 重启后无网诊断 + WiFi/飞行模式分阶段恢复模块
├── modules/polaris-swapfile/      # 每次开机自动创建/回环挂载/启用 swapfile 模块
├── modules/polaris-pdcharge/      # 实验性 PD/PPS PDO 选档模块（usbpd0/select_pdo）
└── docs/
    ├── BUILD-REPORT.md            # 本次成功构建的完整记录与校验结果
    ├── PPS-KERNEL-BUILD-REPORT.md # PPS 9V 内核变体构建记录
    └── BUILD-LOG-EXCERPT.md       # CNB 阶段状态与关键日志摘录
```

## 固定版本

| 组件 | 固定点 |
|---|---|
| 内核 fork | `https://github.com/qjjer/android_kernel_xiaomi_sdm845.git` |
| 内核分支（当前流水线，PPS 9V 变体） | `polaris-sukisu-nova-pps` |
| fork tip commit（PPS 变体） | `f28ddee7fc6d9b4d34efe628677804c71ea83035` |
| 原稳定内核分支 | `polaris-sukisu-nova-susfs` @ `7663113dde0cba83874a0bf2d2cd7724ea735438` |
| 官方基线 | `b6fde6a2f450b5bac9a3db05b3cae3aa835be608`（LineageOS `lineage-22.2`） |
| Clang | Android prebuilt `clang-r547379`，Clang 20.0.0 / LLD 20.0.0 |
| SukiSU Nova | `builtin-new` @ `5a3ec4145059ed2c4f22c70a16a28a616e104c33` |
| AnyKernel3 | `osm0sis/AnyKernel3` @ `41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1` |

fork 的 PPS 变体分支（`polaris-sukisu-nova-pps`）在原三个提交上新增一个提交：

```text
081678ca4acb  zram: default to LZ4 on polaris 4.9
8bd879999d9c  susfs: import v2.4.0 core and 4.9 compatibility
7663113dde0c  susfs: add 4.9 inline hooks for SukiSU Nova builtin-new
0194f9f21c97  usb: pd: raise polaris PPS APDO voltage limit to 9V
3909d6d0c7dc  usb: pd: auto-select fixed 9V or PPS 9V/2A on polaris
f28ddee7fc6d  usb: pd: request 2A operating current on fixed 9V PDO
```

相对官方基线：29 个文件、+4810 / -9。

## 流水线步骤

`.cnb.yml` 在 CNB 配置仓库 `main` 分支收到 push 时运行：

1. **00 install dependencies**：Ubuntu 22.04 安装交叉 GCC、Clang 构建所需的 host 工具、zip/unzip、lz4 等。
2. **01 sync kernel source**：`--depth 1` 克隆 fork 分支，校验 tip 必须等于 `KERNEL_TARGET_COMMIT`，并检查 4.9.337、SUSFS v2.4.0 与 inline hook 标记。
3. **02 sync toolchain & AnyKernel3**：下载 Clang `r547379`；克隆 AnyKernel3 并 checkout 到固定提交。
4. **03 wire SukiSU Nova**：克隆 `builtin-new` 并校验 commit；创建 `drivers/kernelsu -> ../KernelSU/kernel` 符号链接，向 `drivers/Makefile`、`drivers/Kconfig` 添加 KSU 入口。
5. **04 prepare defconfig**：以 `vendor/xiaomi/mi845_defconfig` 为基线，合并 `polaris.config` 和 `/workspace/work/out/polaris-sukisu-nova.config`，运行 `olddefconfig`，逐项断言最终 `.config` 与源码默认 LZ4。
6. **05 build kernel**：使用 Clang/LLD 构建，`make -j6`；成功后确认 `Image.gz-dtb` 是新生成的、非空。
7. **06 package AnyKernel3**：校验并改写 AnyKernel3 配置，移除上游模板残留的 tuna 示例，打包为固定文件名 ZIP 并生成 `.sha256`。
8. **upload**：用 `cnbcool/attachments:latest` 上传 ZIP 与 `.sha256`。

### 关键实现说明（踩过的坑）

- **ZRAM 三行要求不存在**：官方 4.9 树和供体树均没有 `CONFIG_ZRAM_DEF_COMP_LZ4`。`04_prepare_defconfig.sh` 不伪造该配置项，而是校验：
  - 最终 `.config`：`CONFIG_ZRAM=y`、`CONFIG_CRYPTO_LZ4=y`、`CONFIG_ZSMALLOC=y`
  - 源码：`drivers/block/zram/zram_drv.c` 中 `default_compressor = "lz4";`
  - 后端：`drivers/block/zram/zcomp.c` 注册 `"lz4"`
- **SUSFS 不是简单打上游补丁**：上游 `simonpunk/susfs4ksu` 的 4.9 分支版本偏旧（v1.5.5 线），`SukiSU_patch/4.9` 也因上下文不匹配无法直接应用。因此采用 Coconutat 4.9 + SUSFS v2.4.0 的实际源码改动，并用手工 inline hook 接入 Nova。
- **`fs/proc/base.c` 的基线对齐**：回退了供体里与 SUSFS 无关的 `totalram_pages()` 回移，保留官方 4.9 的 `totalram_pages` 变量。
- **`fs/namei.c`**：去掉了 `filename_lookup()` 的 `static`，供 SUSFS 的 `faccessat` hook 调用。
- **AnyKernel3 的变量名**：当前上游只认大写 `BLOCK=` / `NO_MAGISK_CHECK`，不沿用 Coconutat 旧模板的小写拼写。最终打包的 `anykernel.sh` 中明确是：

  ```text
  BLOCK=/dev/block/bootdevice/by-name/boot;
  IS_SLOT_DEVICE=auto;
  do.devicecheck=1
  device.name1=polaris
  NO_MAGISK_CHECK=1;
  ```

- **AnyKernel3 上游模板自带 tuna 示例**：如果只改设备名，会残留 `init.tuna.rc` / `fstab.tuna` / `patch_fstab` 等无关操作。`06_package_anykernel3.sh` 将 `# boot install` 到 `## end boot install` 之间替换为通用的 `dump_boot; write_boot;`，并断言没有这些示例残留。
- **`patches/` 与流水线关系**：流水线直接克隆已包含三个提交的 fork 分支，不在运行时 `git am` 这些补丁；补丁用于审计或重建分支。三个补丁均验证可干净应用到官方基线 index。

## 本次成功构建

| 项目 | 值 |
|---|---|
| CNB 配置仓库 | `qjjer/polaris-kernel-cnb`（Private） |
| 配置提交 | `41515ffcf56c8c6c03d3752d1e8bc73d791bdd58` |
| 流水线 SN | `cnb-2s6-1ka648hcs`（`cnb-2s6-1ka648hcs-001`） |
| 状态 | **success** |
| 耗时 / 用量 | 698,122 ms（约 11m 38s）/ 1.55 核时 |
| 运行标签 | `ARCH=amd64, cpus=8, memory=16` |
| 日志 | https://cnb.cool/qjjer/polaris-kernel-cnb/-/build/logs/cnb-2s6-1ka648hcs |
| 附件 | https://cnb.cool/qjjer/polaris-kernel-cnb/-/commit/41515ffcf56c8c6c03d3752d1e8bc73d791bdd58?tab=attachments |

构建日志中的集成证据：

```text
-- SukiSU-Nova version: 30007 [v3.0.0-5a3ec414@builtin-new]
-- KERNEL_VERSION: 4.9
-- KERNEL_TYPE: Non-GKI
-- SukiSU-Nova: using SUSFS_INLINE_HOOK
-- KernelSU Manager package name: com.sukisu.nova
-- SUSFS_VERSION: v2.4.0
CC      drivers/kernelsu/ksu.o
LD      drivers/kernelsu/kernelsu.o
LD      drivers/kernelsu/built-in.o
LD      vmlinux
OBJCOPY arch/arm64/boot/Image
GZIP    arch/arm64/boot/Image.gz
CAT     arch/arm64/boot/Image.gz-dtb
[05] Kernel build completed successfully.
```

详细记录与验证见 [docs/BUILD-REPORT.md](docs/BUILD-REPORT.md)，关键日志见 [docs/BUILD-LOG-EXCERPT.md](docs/BUILD-LOG-EXCERPT.md)。

## 重新构建

1. CNB 配置仓库需要两份仓库：
   - `qjjer/polaris-kernel-cnb`：本仓库的 `.cnb.yml` 与 `scripts/`
   - `qjjer/cnb-secrets`：`secrets.yml`（当前仅空 YAML 占位；流水线只用平台自带 `CNB_TOKEN`，无需额外密钥）
2. 把 `.cnb.yml` 与 `scripts/` 推到 CNB 配置仓库 `main` 分支，或在 CNB Web 端手动触发。
3. 若 fork 分支新增提交，先更新 `.cnb.yml` 中的 `KERNEL_TARGET_COMMIT` 为新的 tip，否则 `01_sync_kernel_source.sh` 会拒绝继续。
4. 若换工具链，覆盖 `CLANG_URL`；主选仍是 Coconutat 同款 `clang-r547379`。
5. 若更新 Nova `builtin-new`，更新 `KSU_COMMIT` 后需重新检查 `03` 的 Kconfig 断言和 `04` 的配置项。

> `.cnb.yml` 的 imports 指向 `https://cnb.cool/qjjer/cnb-secrets/-/blob/main/secrets.yml`；token 真实值从不进入本仓库或脚本。

## 真机与限制

- 用户已确认刷入成功；ZIP 完整性、哈希、内核镜像格式、Nova/SUSFS 编译接入均由构建日志或产物验证。
- 未在仓库中记录刷机后的逐项运行时检查（例如 SukiSU 管理器授权、每个 SUSFS 功能开关、`/sys/block/zram0/comp_algorithm` 的实际输出）。如需排查，可在设备上查看这些运行时状态。
- 本内核基于 LineageOS 22.2 4.9.337 官方树；不保证与其它 ROM、其它设备或其它内核版本兼容。
- 刷机有变砖风险，请先备份 `boot` 分区并确保有可恢复的 fastboot/橙狐环境。

## 许可证 / License

本仓库原创的构建流水线、脚本、补丁整理与文档采用 **GNU General Public License v2.0 only**：

```text
SPDX-License-Identifier: GPL-2.0-only
```

完整许可条款见 [LICENSE](LICENSE)。

选择 GPL-2.0-only 是为了与 Linux 4.9 / LineageOS 内核及其衍生改动的许可证保持一致。构建过程中拉取的第三方组件（SukiSU Nova、SUSFS、AnyKernel3、Android Clang 工具链等）仍归各自原作者所有，并遵循各自的原始许可；本仓库不对这些第三方组件重新授权。

## 致谢 / 参考

- [LineageOS/android_kernel_xiaomi_sdm845](https://github.com/LineageOS/android_kernel_xiaomi_sdm845) — 官方 4.9.337 基线
- [SukiSU-Nova/SukiSU-Nova](https://github.com/SukiSU-Nova/SukiSU-Nova) — Nova builtin-new
- [simonpunk/susfs4ksu](https://github.com/simonpunk/susfs4ksu) — SUSFS
- [Coconutat/android_kernel_xiaomi_sdm845](https://github.com/Coconutat/android_kernel_xiaomi_sdm845) — 4.9 SUSFS v2.4.0 源码适配供体
- [osm0sis/AnyKernel3](https://github.com/osm0sis/AnyKernel3) — 打包模板
- [huangdihd](https://github.com/huangdihd) — 4.9 参考构建配置

---

**禁止倒卖，倒卖的是狗。**
