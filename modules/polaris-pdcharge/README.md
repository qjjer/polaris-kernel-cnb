# Polaris PDCharge

面向 **小米 MIX 2S（polaris）/ LineageOS 22.2** 的 **实验性 PD/PPS 选档模块**（SukiSU/KernelSU）。

> **2026-12-20 更新：** 用户实测本模块 v0.1.0 未能解决 CUKTECH 10 Ultra 握手后掉 5V 的问题。现在优先使用 **`v1.1.0-polaris-pps` 自动选档内核**：内核在首次 Request 前会自动选择固定 9V 或 PPS 9V/2A，**不需要安装本模块**。本模块保留作为诊断/手动选档工具；测试新内核时请先停用本模块，避免它写入 `select_pdo` 干扰。

它参考了 FreePPS 的思路，但**不是 FreePPS 的移植**：FreePPS 主要面向 MIUI/HyperOS，依赖 `qcom-battery/pd_verifed`、`xm_power` 等小米私有节点，并且只负责“解锁/伪造验证状态”，并不实现 PD/PPS 协议。LineageOS 的 polaris 内核没有导出这些节点，所以 FreePPS 无法直接使用。

本模块改用这颗 4.9 内核**已经存在**的 PD 3.0/PPS 策略引擎和用户态接口：

```text
/sys/class/usbpd/usbpd0/pdo_h       # 充电头 PDO 列表
/sys/class/usbpd/usbpd0/contract    # implicit / explicit
/sys/class/usbpd/usbpd0/src_cap_id  # source capabilities id
/sys/class/usbpd/usbpd0/select_pdo  # 请求指定 PDO / PPS
/sys/class/usbpd/usbpd0/rdo_h       # 当前 Request Data Object
```

> 仅限 **自定义 boot + SukiSU root**。如果 USB-A 口 QC3 已经能正常 18W，优先用 USB-A，不必用本模块折腾 C 口 PD。

## 它做什么

开机后 `service.sh` 启动后台守护进程：

1. 轮询 USB 是否在线、PD 是否进入 `explicit` contract；
2. 读 `pdo_h` 并把 PDO 列表写入日志；
3. 如果 `ENABLE=1`，通过 `select_pdo` 请求配置好的 PDO：
   - `MODE=fixed`（默认）：请求固定 PDO，例如 `PDO_INDEX=2` = **9V/3A**；
   - `MODE=pps`：请求 PPS APDO，例如 `PDO_INDEX=6` + `PPS_UV=9000000`、`PPS_UA=2000000`（9V/2A = 18W）。
4. 写完后读 `rdo_h` 和 `usb/voltage_now` 记录结果；失败会隔 `RETRY_SECONDS` 再试。

**不会修改内核、不会新增 PD 协议、不会强制超过内核安全上限。** 当前内核里：

- 固定 PDO 最高 **9V**（`mi,pd_vbus_max_limit = <9000000>`）；
- PPS APDO 请求在原始 `v1.0.0` 内核里被 `MAX_ALLOWED_APDO_UV` 限制为 **5.8V**；新的 **`v1.1.0-polaris-pps`** 内核把该上限提高到 **9V**（仍受 `mi,pd_vbus_max_limit = 9V` 限制）。本模块 v0.1.1 默认按 PPS 9V/2A 请求，在旧内核上内核会自动夹回 5.8V。
- 真正的协议握手仍由内核 `policy_engine.c` + `qpnp-pdphy` + 充电头完成。

## 酷态科 10 号超级电能充 Ultra（AD1204U）PDO 对应

根据公开拆解，CUKTECH 10 Ultra 的 USB-C 口：

| 接口 | 固定 PDO | PPS APDO |
|---|---|---|
| C1 / C2 | PDO1 5V/3A，**PDO2 9V/3A**，PDO3 12V/3A，PDO4 15V/3A，PDO5 20V/5A | PDO6 5–11V/5A，PDO7 5–20V/5A |
| C3 | PDO1 5V/3A，**PDO2 9V/3A**，PDO3 12V/2.5A，PDO4 15V/2A | PDO5 5–11V/3A |
| USB-A | QC3.0：5V/3A、9V/2A、12V/1.5A、11V/3A | 不支持 PD/PPS（用 QC3） |

所以：

- 默认 `MODE=fixed`、`PDO_INDEX=2` 对 CUKTECH 的 C1/C2/C3 都是请求 **9V 固定档**；
- 想试 PPS：C1/C2 用 `MODE=pps`、`PDO_INDEX=6`（5–11V/5A）或 `7`（5–20V/5A）；C3 用 `PDO_INDEX=5`。配合 `v1.1.0-polaris-pps` 内核可请求 9V/2A；旧 `v1.0.0` 内核只能到 5.8V 档。

## 安装

1. 下载 `polaris-pdcharge-v0.1.0.zip`；
2. SukiSU Nova 管理器 → 模块 → 从本地安装 → 重启；
3. 插上充电头，等 3–5 秒，查看日志：

```bash
su -c 'sh /data/adb/modules/polaris-pdcharge/bin/pdcharge.sh status'
```

或点模块 **Action**（会先尝试选档一次，再打印完整状态：PDO/RDO/电压/电流/最近日志）。

## 配置

`/data/adb/polaris-pdcharge/config`（首次运行从 `config.example` 复制）：

```text
ENABLE=1          # 0 = 只观察记录，不写 select_pdo
MODE=fixed        # fixed 或 pps
PDO_INDEX=2       # 1-7，按 pdo_h 的实际编号
PPS_UV=9000000    # 仅 MODE=pps；需要 v1.1.0-polaris-pps 内核，旧内核自动夹到 5.8V
PPS_UA=2000000    # 仅 MODE=pps；9V/2A=18W；不能超过 APDO 最大电流
POLL_SECONDS=1
RETRY_SECONDS=5
```

修改后**重启**，或重启模块/结束旧守护进程：

```bash
su -c 'kill $(cat /data/adb/polaris-pdcharge/daemon.pid)'
su -c 'sh /data/adb/modules/polaris-pdcharge/service.sh'
```

也可以先设 `ENABLE=0` 只观察：插上充电头后点 Action，看 `pdo_h`/`contract`/`rdo_h` 和 `dmesg`，再决定用哪个 PDO。

## 日志与排查

日志：`/data/adb/polaris-pdcharge/logs/pdwatch.log`（超过 `MAX_LOG_BYTES` 自动转存 `.1`）。

Action 或 `status` 输出：

- USB 的 `online` / `real_type` / `pd_active` / `pd_voltage_max` / `pd_current_max` / `voltage_now` / `current_now`；
- `contract`、`src_cap_id`、`rdo_h`、`pdo_h`、`get_pps_status`；
- 最近 45 行 `pdwatch.log`。

常见结果：

- `FAIL: ... contract=implicit`：PD 还没进入显式 contract，或充电头/线没建立 PD；
- `FAIL: select_pdo write failed: Device or resource busy`：状态机还没到 SNK_READY，守护进程会重试；
- `FAIL: select_pdo write failed: Invalid argument`：PDO 编号/电压/电流不在充电头声明范围内，或内核拒绝（例如 PPS 超限）；
- 写入后 `usb_voltage_now` 仍为 5000000 或掉 0：充电头没有接受该请求/触发保护，说明此充电头与这台老设备的 PD 配合仍失败，换 USB-A QC3 更稳。

## 限制与风险

- **实验性**：不保证能修复“握上协议就掉 5V”；它只能主动请求一个充电头声明支持的 PDO。
- 不实现 PD/PPS 协议本身；不能超过 PMI8998/SMB1355 与内核限制。MIX 2S 官方只标 QC3.0 18W，不要指望 CUKTECH 的 100W/120W。
- 原始 `v1.0.0` 内核的 PPS 上限为 5.8V；要 PPS 9V 请刷 `v1.1.0-polaris-pps` 内核（把 `MAX_ALLOWED_APDO_UV` 提到 9V，固定 PDO 9V 上限不变）。这是内核改动，不是本模块能单独完成的。
- 若请求 9V 后充电头异响、断电或手机异常发热，立即拔掉并在管理器里停用本模块；优先使用 USB-A 口 QC3。

## 卸载

管理器里停用/卸载模块并重启；需要时清理：

```bash
su -c 'kill $(cat /data/adb/polaris-pdcharge/daemon.pid) 2>/dev/null; rm -rf /data/adb/polaris-pdcharge'
```

## 参考

- FreePPS: https://github.com/Seyud/FreePPS （面向 MIUI/HyperOS 的 PPS 解锁模块；本模块只参考其“通过 sysfs 解锁/选择 PPS”的思路）
- CUKTECH 10 Ultra 拆解: https://www.chargerlab.com/teardown-of-cuktech-10-gan-charger-ultra-ad1204u/
- 许可证：GPL-2.0-only
