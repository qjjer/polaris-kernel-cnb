# Polaris SwapFile

为 **小米 MIX 2S（polaris）** 在**每次开机时自动创建/启用 swapfile，并先挂到回环设备（loop device）再 `mkswap`/`swapon`** 的 SukiSU/KernelSU 模块。

> **重要：不要再用 Polaris ZRAM。** 本机实测 ZRAM 会导致黑屏、重启和卡死，Polaris ZRAM 已从 GitHub 下架并移除；本模块改用 **swapfile + loop 设备**。使用前请先在 SukiSU 管理器卸载 Polaris ZRAM 及任何其它 ZRAM/swap 模块，然后重启。

## 默认配置（6GB RAM / 128GB 存储）

```text
SWAPFILE_PATH=/data/vendor/swap/swapfile
SWAPFILE_MB=4096        # 4 GB 实际存储空间
SWAPPINESS=100
SWAP_PRIORITY=100
FORCE_RECONFIG=1
```

全部可在 `/data/adb/polaris-swapfile/config` 调整；默认 4GB，128GB 版本空间足够，想省空间可改成 2048/3072。

## 原理

1. 在 `/data/vendor/swap/swapfile` 创建指定大小的文件（优先 `fallocate`；失败则 `dd` 写零，较慢）。该目录由 LineageOS `init.qcom.rc` 创建用于 swap。
2. 找一个空闲的 loop 设备（优先 `losetup -f`，失败则扫描 `/sys/block/loop*` 里未关联的），执行：
   ```text
   losetup /dev/block/loopN /data/vendor/swap/swapfile
   mkswap /dev/block/loopN
   swapon -p 100 /dev/block/loopN
   ```
   写入系统的 swap 设备是 **`/dev/block/loopN`**，不是直接对文件 `swapon`。
3. 写入 `vm.swappiness`。

## 开机流程

- `service.sh`（late_start）：执行 `setup`，创建/挂载/启用 swapfile。这样不会像 `post-fs-data` 那样在开机早期同步阻塞；4GB 首次创建也放在服务阶段。
- `boot-completed.sh`：执行 `tune`，ROM 的 init/power 脚本跑完后再写一次 `vm.swappiness`；若 swapfile 尚未启用则重试（不强制重置活动 swap）。
- `action.sh`：**立即应用配置**（等价于手动重建/启用）并显示状态；失败时附带最近 3 次 `setup`/`tune` 开机日志。

**不会自动重启、不会改动 CPU/GPU 频率或温控阈值。** swapfile 是真实的存储空间，会带来写入/闪存磨损，容量不要无脑拉满。

## 安装

1. 先卸载 Polaris ZRAM（以及其它 ZRAM/swap 扩展模块），重启一次。
2. 下载 `polaris-swapfile-v0.1.0.zip`。
3. SukiSU Nova 管理器 → 模块 → 从本地安装。
4. 重启（系统自带重启），或安装后直接点模块 **Action** 创建并启用。

首次创建 4GB 文件需要几秒到更久（取决于存储速度和 `fallocate` 支持）；可点 Action 查看状态/日志。

## 查看状态

Action 按钮或：

```bash
su -c 'sh /data/adb/modules/polaris-swapfile/bin/swapfile.sh status'
```

会显示：

- swapfile 是否存在、大小（`bytes` 和 MB）
- 对应的 loop 设备（如 `/dev/block/loop7`）及 backing file
- `/proc/swaps`（应出现 `/dev/block/loopN`）
- `vm.swappiness`
- 最近 `setup`/`tune` 日志

也可直接看：

```bash
cat /proc/swaps
cat /sys/block/loop*/loop/backing_file
```

日志在 `/data/adb/polaris-swapfile/logs/<时间>-<setup|tune|action|manual|status>-<pid>/summary.log`，默认保留最近 15 次。

## 修改大小/重新创建

编辑 `/data/adb/polaris-swapfile/config` 中的 `SWAPFILE_MB`，例如改 3GB：

```bash
su -c 'sed -i "s/^SWAPFILE_MB=.*/SWAPFILE_MB=3072/" /data/adb/polaris-swapfile/config'
```

然后重启，或点 **Action** 立即重建。`FORCE_RECONFIG=1` 时，如果旧 swapfile 正在使用或大小不同，会先 `swapoff` 旧的 loop 设备、`losetup -d`，再重建文件并重新挂载。若 `swapoff` 失败，脚本会保留现有 swap，不会硬拆。

## 常见失败

- **`losetup` 失败/找不到空闲 loop**：确认内核有 loop 支持；看 Action 输出的 `FAIL:` 和最近开机日志。可看 `cat /sys/block/loop*/loop/backing_file` 判断哪些 loop 已被占用。
- **`swapon` 失败**：可能文件没有正确 attach 到 loop、SELinux 拒绝，或空间不足/文件损坏。日志会记录 `mkswap`/`swapon` 输出。
- **swap 未生效**：确认先卸载了 ZRAM 模块且已重启；确认 `/proc/swaps` 里出现 `/dev/block/loopN`。不要用 SukiSU 软重启，改用系统自带重启。
- **想复用已有 swapfile**：把 `SWAPFILE_PATH` 改成现有文件路径并把 `FORCE_RECONFIG=0`（或确保大小一致）；但不要和其它 swap 模块同时管理同一个文件。

## 卸载与清理

在 SukiSU 管理器移除模块并重启后，手动清理：

```bash
su -c 'swapoff /dev/block/loopN 2>/dev/null; losetup -d /dev/block/loopN 2>/dev/null'
su -c 'rm -f /data/vendor/swap/swapfile'
su -c 'rm -rf /data/adb/polaris-swapfile'
```

（`loopN` 以 `/proc/swaps` / `losetup -j /data/vendor/swap/swapfile` 实际结果为准。）

## 备注

- 本模块解决了“不能用 zram 只能用 swapfile”的方案落地；它不是温控/性能调度模块。高温自动重启仍应优先检查电池/供电/散热。
- 与仓库一致的许可证：GPL-2.0-only。
