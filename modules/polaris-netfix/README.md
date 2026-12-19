# Polaris NetFix

面向 **小米 MIX 2S（polaris）/ LineageOS 22.2 / SukiSU Nova** 的网络诊断与分阶段自愈模块。

针对现象：**重启后 WiFi 显示已连接，但整机无法访问互联网；使用系统自带重启后恢复**。由于目前还没有失败现场日志，这个模块同时是：

1. **诊断器**：如果开机后网络异常，先把当时的网络状态、路由、`logcat`、`dmesg`、模块列表等保存到 `/data/adb/polaris-netfix/logs/`；
2. **临时自愈**：在确认“WiFi 已连接但确实无网”后，依次尝试：
   - 第 1 阶段：WiFi 关闭/重新打开；
   - 第 2 阶段：飞行模式开/关（会同时重置蜂窝网络）；
   - **不会自动重启设备**，也不会在正常联网时做任何操作。

> 这不是内核对症修复，也不是已证实的根因修复。它是否有效取决于断网是否由 WiFi/网络服务状态卡死引起；如果根因是模块冲突或内核问题，日志会帮助我们继续定位。模块本身不修改 `/system`、不加载内核模块、不触碰 SUSFS 配置。

## 安装

1. 下载 `polaris-netfix-v0.1.0.zip`。
2. 打开 **SukiSU Nova 管理器 → 模块 → 从本地安装**，选择该 ZIP。
3. 重启手机（建议用系统自带的重启，以便模块在干净状态下首次运行）。

安装后模块目录：`/data/adb/modules/polaris-netfix/`。

## 使用

### 自动模式

每次正常开机（以及 SukiSU 软重启后重新执行 boot-completed 时），`boot-completed.sh` 会在后台运行：

1. 等待 `sys.boot_completed=1`，再等待最多 25 秒让 WiFi/移动网络正常上线；
2. 用公网 IP（`223.5.5.5`、`119.29.29.29`）和 HTTP 204 探针确认是否有互联网；
3. 如果正常，直接退出，不写诊断大文件；
4. 如果无网且 **WiFi 已连接**、未开飞行模式，则采集诊断日志；
5. 尝试 WiFi 开关一次；如果仍无网，再尝试飞行模式开关一次；
6. 每次尝试结果都写入该次日志的 `summary.log`，然后退出。

如果重启后 WiFi 只是没有连接（`Wifi is not connected`），自动模式不会去切换 WiFi；可以在连上 WiFi 后，点管理器里的模块 **Action** 按钮手动执行。

### 手动 Action

在 SukiSU Nova 管理器的模块页面点击本模块的 **Action** 按钮，会立即执行：

- 联网检查 → 失败则记录诊断日志 → WiFi 开关 → 仍失败则飞行模式开关；
- 结果直接输出在管理器里。

如果模块安装后管理器不显示 Action 按钮，也可以在 root 终端执行：

```bash
sh /data/adb/modules/polaris-netfix/bin/netfix.sh manual
```

## 日志

每次需要诊断时，会在以下目录生成一份现场：

```text
/data/adb/polaris-netfix/logs/<时间>-<boot|manual>-<pid>/
├── summary.log          # 模块自身步骤与结果
├── state.txt            # uptime / boot_id / wifi 状态 / 飞行模式 / uname
├── props.txt            # getprop
├── net.txt              # ip addr / ip route / ip rule / proc net 表
├── probes.txt           # ping 与 wget 探针结果
├── connectivity.txt.gz  # dumpsys connectivity
├── wifi.txt.gz          # dumpsys wifi
├── netd.txt.gz          # dumpsys netd
├── logcat.txt.gz        # logcat -b all
├── kernel-logcat.txt.gz # logcat -b kernel
├── dmesg.txt.gz         # dmesg（若内核权限允许）
└── modules.txt          # /data/adb/modules 及各个 module.prop
```

默认只保留最近 5 次。正常联网时不会生成这些大文件。

取日志：

```bash
adb shell su -c 'tar -czf /sdcard/polaris-netfix-logs.tgz -C /data/adb/polaris-netfix logs'
adb pull /sdcard/polaris-netfix-logs.tgz
```

或者直接在 root 终端查看 `summary.log` 与 `probes.txt`。

## 配置

首次运行会从 `config.example` 复制一份到：

```text
/data/adb/polaris-netfix/config
```

可编辑的项：

| 项 | 默认 | 说明 |
|---|---:|---|
| `AUTO_FIX` | `1` | 开机发现异常时是否自动尝试修复；设为 `0` 只记录日志 |
| `ALLOW_AIRPLANE_TOGGLE` | `1` | WiFi 开关无效后，是否允许再尝试飞行模式开关 |
| `STARTUP_WAIT` | `25` | 开机后等待正常联网的秒数 |
| `WIFI_RECOVER_WAIT` | `20` | WiFi 开关后等待恢复的秒数 |
| `AIRPLANE_RECOVER_WAIT` | `25` | 飞行模式开关后等待恢复的秒数 |
| `MAX_LOGS` | `5` | 最多保留的日志目录数 |
| `PING_TARGETS` | `223.5.5.5 119.29.29.29` | 公网 IP 探针 |
| `HTTP_URLS` | gstatic 204 / baidu | ICMP 全部失败时的 HTTP 回退探针 |

例如只诊断、不自动改网络状态：

```bash
su -c 'sed -i "s/^AUTO_FIX=.*/AUTO_FIX=0/" /data/adb/polaris-netfix/config'
```

## 卸载

在 SukiSU Nova 管理器里移除模块即可。`/data/adb/polaris-netfix/` 下的配置和日志不会自动删除，确认不需要后可手动删除：

```bash
su -c 'rm -rf /data/adb/polaris-netfix'
```

## 为什么不是直接改内核？

代码审查确认了两处启动时序风险（SUSFS `/sdcard` 监控失败后静态 key 不清除、默认 umount 策略），但尚未抓到失败现场，无法确定它们就是“全机偶发无网”的直接原因。本模块先提供：

- 不重刷内核即可验证“WiFi/飞行模式重置能否救回”；
- 下次故障时的第一手现场日志（`logcat`、`dmesg`、路由、探针、模块列表），用于区分 WiFi 驱动/网络服务/模块冲突；
- 如果最终确认是内核问题，再基于日志修内核/重编，而不是盲改。

## 许可

与 `qjjer/polaris-kernel-cnb` 仓库一致：GPL-2.0-only。
