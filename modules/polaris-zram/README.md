# Polaris ZRAM

为 **小米 MIX 2S（polaris）** 在**每次开机时自动配置并启用 `zram0`（LZ4 压缩内存 + swap）**的 SukiSU/KernelSU 模块。

针对 **6GB RAM + 128GB 存储**版本，默认配置：

```text
ZRAM_SIZE_MB=2048      # 2 GB 未压缩 zram 容量
COMP_ALGORITHM=lz4     # 本项目内核已默认 LZ4
SWAPPINESS=100
SWAP_PRIORITY=100
```

全部可在 `/data/adb/polaris-zram/config` 调整，不需要重编内核。

> 这是 ZRAM/swap 模块，不是“放宽温控”的模块。它不会改动 CPU/GPU 频点、温控阈值或充电策略；如果你正在因为高温自动重启，请先排查电池/供电/散热，ZRAM 不能替代温控保护。

## 前提

- 内核：`CONFIG_ZRAM=y`、`CONFIG_CRYPTO_LZ4=y`（本项目 `v1.0.0` 内核已满足；`zram0` 是内核内建功能，不需要额外 `.ko`）。
- 当前 boot 有 SukiSU/KernelSU root（例如本项目自定义内核）。原版 boot 没 root 时本模块不会运行。
- 不要同时装其它 ZRAM/swap 模块，避免两边打架。

## 安装

1. 下载 `polaris-zram-v0.1.2.zip`。
2. SukiSU Nova 管理器 → 模块 → 从本地安装，选择 ZIP。
3. 重启。

安装后目录：`/data/adb/modules/polaris-zram/`。

## 开机流程

模块会在三个启动点执行同一个幂等脚本：

1. `post-fs-data.sh`（早期）：如 `zram0` 未启用，设置压缩算法 `lz4`、容量 `disksize`，`mkswap` 后 `swapon`；设置 `vm.swappiness`。
2. `service.sh`（late_start）：检查；如果早期没启用成功则重试一次；如果已有活动的 `zram0`，**不会**强制 swapoff 重置。
3. `boot-completed.sh`（开机完成后）：再次写入 `vm.swappiness`，避免被 ROM 的 init/power 脚本覆盖回其它值。

`FORCE_RECONFIG` 只用于早期 `post-fs-data` / 手动模式：若发现 `zram0` 已经以其它容量或压缩算法启用，默认会 `swapoff → reset → 按本配置重建`。如果 `swapoff` 失败，脚本会放弃并保留现有 swap，避免把正在使用的交换区强行清掉。`service.sh` / `boot-completed.sh` 重试时永不重置活动 swap。

## 修改容量/配置

首次运行会生成：

```text
/data/adb/polaris-zram/config
```

默认是 6+128 版本的 2048 MB。要改容量，例如 3GB：

```bash
su -c 'sed -i "s/^ZRAM_SIZE_MB=.*/ZRAM_SIZE_MB=3072/" /data/adb/polaris-zram/config'
```

重启后生效。也可以在改完后立刻手动重建：

```bash
su -c 'sh /data/adb/modules/polaris-zram/bin/zram.sh manual'
```

手动重建会 `swapoff`/reset 当前 `zram0`；如果系统已经在大量使用 swap，可能失败或造成内存压力，建议优先重启生效。

配置项：

| 项 | 默认 | 说明 |
|---|---:|---|
| `ZRAM_SIZE_MB` | `2048` | zram 未压缩容量（MB）。6GB 机型 2048 平衡，3072/4096 更激进；8GB 机型可 3072–4096 |
| `COMP_ALGORITHM` | `lz4` | 压缩算法；本项目内核要求并使用 `lz4` |
| `SWAPPINESS` | `100` | 写入 `/proc/sys/vm/swappiness` |
| `SWAP_PRIORITY` | `100` | 传给 `swapon -p`，高于普通 swapfile 时优先用 zram |
| `FORCE_RECONFIG` | `1` | 1 = 早期发现容量/算法不同则重建；0 = 只配置未启用的 zram |
| `KEEP_LOGS` | `15` | 保留最近多少次运行日志 |

## Action 按钮与手动操作

从 **v0.1.1** 起，管理器模块的 **Action** 按钮会**立即应用配置**（启用或重建 zram0），然后显示状态；如果失败，还会附带最近 3 次开机阶段（`setup`/`ensure`/`tune`）的日志，方便直接看出失败在哪一步。

只想查看状态、不改动 zram 时用：

```bash
su -c 'sh /data/adb/modules/polaris-zram/bin/zram.sh status'
```

它会显示：

- zram0 的 `disksize` 与压缩算法（应为 `[lz4]`）
- `/proc/swaps`
- `vm.swappiness`
- `mm_stat`（已用内存、压缩率等，启用后才有意义）
- 设备节点 `/dev/block/zram0` 是否存在
- 日志路径，以及最近开机阶段日志的摘要

系统自带查看：

```bash
adb shell cat /proc/swaps
adb shell cat /sys/block/zram0/comp_algorithm
adb shell cat /sys/block/zram0/disksize
```

日志保存在 `/data/adb/polaris-zram/logs/<时间>-<setup|ensure|tune|manual|status|action>-<pid>/summary.log`，默认保留最近 15 次。

## 版本修复记录 / 第一次没生效？

- **v0.1.2（当前）**：修复 Android `/system/bin/sh`（mksh）**32 位有符号算术溢出**。`2048 * 1024 * 1024 = 2147483648` 超出 32 位上限，变成 `-2147483648`，导致 `FAIL: cannot write disksize=-2147483648`。现在用十进制字符串倍增计算字节数，2048/3072/4096 MB 都不会溢出。如果你在日志里看到这个负数错误，直接升级 v0.1.2。
- **v0.1.1**：Action 按钮从“只查看状态”改为“立即应用配置并显示状态/最近开机日志”。
- **v0.1.0**：首个版本；Action 只是只读状态，不会真正配置 zram。

如果你在 v0.1.0 看到 `zram0 disksize: 0 bytes (0 MB)`、`/proc/swaps` 只有表头，说明还没有执行过配置。请升级到 **v0.1.2** 后点一次 Action，或直接重启（开机脚本会自动配置）。

如果重启后仍然 `disksize=0`：

1. 确认模块在 SukiSU 里已启用，且当前是带 root 的自定义 boot；安装/更新模块后要用**系统自带重启**，不要用软重启。
2. 点 Action 查看 `summary.log` 里的 `FAIL:` 行并发出来；常见是 `/dev/block/zram0` 设备节点问题、`mknod`/SELinux 限制、`mkswap`/`swapon` 失败或另一个 swap 模块占用。
3. 也可以在 root 终端抓：
   ```bash
   su -c 'ls -l /dev/block/zram0 /dev/zram0; cat /proc/swaps; dmesg | grep -iE "zram|avc.*denied" | tail -40'
   ```

## 卸载

在 SukiSU 管理器里移除模块并重启即可；配置和日志在 `/data/adb/polaris-zram/`，需要时手动删除：

```bash
su -c 'rm -rf /data/adb/polaris-zram'
```

## 备注

- ZRAM 用 CPU 做压缩/解压，**不是免费内存**；容量不是越大越好。6GB 机型从 2048 MB 开始比较稳，如果游戏/后台确实吃紧再加到 3072 MB，观察发热和流畅度。
- 该模块只负责每次开机启动并配置 zram；不会自动开启 ZRAM 以外的内存扩展（如 swapfile、内存扩展分区）。
- 与 `qjjer/polaris-kernel-cnb` 仓库一致，GPL-2.0-only。
