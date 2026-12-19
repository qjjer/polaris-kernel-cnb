#!/system/bin/sh
# Polaris NetFix v0.1.0
# Boot-time network diagnostics and staged recovery for Xiaomi MIX 2S (polaris)
# running SukiSU Nova / KernelSU on LineageOS 22.2.
#
# This is a userspace workaround/diagnostic module, not a kernel change.
# It never reboots the device. It only acts when WiFi is connected (or WiFi is
# enabled in manual mode) and internet probes fail.

set -u
umask 077

PATH="/data/adb/ksu/bin:/system/bin:/vendor/bin:${PATH:-/sbin:/system/sbin:/system/bin:/system/xbin}"
export PATH

MODE="${1:-boot}"
case "$MODE" in
    boot|manual) ;;
    *)
        echo "usage: $0 [boot|manual]" >&2
        exit 2
        ;;
esac

SELF_DIR=${0%/*}
MODDIR=$(cd "$SELF_DIR/.." 2>/dev/null && pwd)
STATE_DIR=/data/adb/polaris-netfix
CONFIG="$STATE_DIR/config"
LOG_DIR="$STATE_DIR/logs"

# Defaults. /data/adb/polaris-netfix/config overrides these.
AUTO_FIX=1
ALLOW_AIRPLANE_TOGGLE=1
STARTUP_WAIT=25
WIFI_RECOVER_WAIT=20
AIRPLANE_RECOVER_WAIT=25
MAX_LOGS=5
PING_TARGETS="223.5.5.5 119.29.29.29"
HTTP_URLS="http://connectivitycheck.gstatic.com/generate_204 http://www.baidu.com/"

mkdir -p "$STATE_DIR" "$LOG_DIR" || exit 1
chmod 0700 "$STATE_DIR" "$LOG_DIR" 2>/dev/null || true

if [ ! -f "$CONFIG" ] && [ -n "$MODDIR" ] && [ -f "$MODDIR/config.example" ]; then
    cp "$MODDIR/config.example" "$CONFIG" 2>/dev/null || true
    chmod 0600 "$CONFIG" 2>/dev/null || true
fi
if [ -f "$CONFIG" ]; then
    # Root-owned, created by this module/user. Values are plain shell assignments.
    # shellcheck disable=SC1090
    . "$CONFIG"
fi

RUN_DIR="$LOG_DIR/$(date +%Y%m%d-%H%M%S)-${MODE}-$$"
mkdir -p "$RUN_DIR" || exit 1
SUMMARY="$RUN_DIR/summary.log"
: > "$SUMMARY"

WIFI_DISABLED_BY_US=0
AIRPLANE_ENABLED_BY_US=0

log() {
    _ts=$(date '+%Y-%m-%d %H:%M:%S')
    echo "$_ts [$MODE] $*"
    echo "$_ts [$MODE] $*" >> "$SUMMARY"
}

cmd_wifi_status() {
    /system/bin/cmd wifi status 2>/dev/null
}

wifi_connected() {
    cmd_wifi_status | grep -q 'Wifi is connected to'
}

wifi_enabled() {
    cmd_wifi_status | grep -q 'Wifi is enabled'
}

airplane_on() {
    _v=$(/system/bin/settings get global airplane_mode_on 2>/dev/null | tr -d '\r\n ')
    [ "$_v" = "1" ]
}

internet_ok() {
    for _t in $PING_TARGETS; do
        if ping -c 1 -W 2 "$_t" >/dev/null 2>&1; then
            return 0
        fi
    done
    # ICMP is blocked on some networks; HTTP is only a fallback.
    for _u in $HTTP_URLS; do
        if wget -q -T 4 -O /dev/null "$_u" >/dev/null 2>&1; then
            return 0
        fi
    done
    return 1
}

wait_for_internet() {
    _limit=$1
    _start=$(date +%s)
    while :; do
        if internet_ok; then
            return 0
        fi
        _now=$(date +%s)
        if [ $((_now - _start)) -ge "$_limit" ]; then
            return 1
        fi
        sleep 2
    done
}

airplane_disable() {
    if /system/bin/cmd connectivity airplane-mode disable >> "$SUMMARY" 2>&1; then
        return 0
    fi
    /system/bin/settings put global airplane_mode_on 0 >> "$SUMMARY" 2>&1 || true
    /system/bin/am broadcast -a android.intent.action.AIRPLANE_MODE --ez state false >> "$SUMMARY" 2>&1 || true
}

cleanup() {
    if [ "$AIRPLANE_ENABLED_BY_US" = "1" ]; then
        log "cleanup: disabling airplane mode"
        airplane_disable || true
        AIRPLANE_ENABLED_BY_US=0
    fi
    if [ "$WIFI_DISABLED_BY_US" = "1" ]; then
        log "cleanup: re-enabling WiFi"
        /system/bin/svc wifi enable >> "$SUMMARY" 2>&1 || true
        /system/bin/cmd wifi set-wifi-enabled enabled >> "$SUMMARY" 2>&1 || true
        WIFI_DISABLED_BY_US=0
    fi
}

trap cleanup EXIT
trap 'exit 143' HUP INT TERM

rotate_logs() {
    _n=0
    # Log directory names are fixed-format timestamps (no spaces); newest first.
    # shellcheck disable=SC2045
    for _d in $(ls -1dt "$LOG_DIR"/* 2>/dev/null); do
        [ -d "$_d" ] || continue
        _n=$((_n + 1))
        if [ "$_n" -gt "$MAX_LOGS" ]; then
            rm -rf "$_d"
        fi
    done
}

capture_diagnostics() {
    log "capturing diagnostics before any repair: $RUN_DIR"

    {
        echo "mode=$MODE"
        date
        echo "uptime=$(cat /proc/uptime 2>/dev/null)"
        echo "boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
        echo "airplane_mode_on=$(/system/bin/settings get global airplane_mode_on 2>/dev/null)"
        echo "wifi_on=$(/system/bin/settings get global wifi_on 2>/dev/null)"
        uname -a 2>&1
        echo "--- cmd wifi status ---"
        /system/bin/cmd wifi status 2>&1
    } > "$RUN_DIR/state.txt" 2>&1 || true

    /system/bin/getprop > "$RUN_DIR/props.txt" 2>&1 || true

    {
        echo '=== ip addr ==='
        ip addr 2>&1
        echo '=== ip route ==='
        ip route 2>&1
        echo '=== ip rule ==='
        ip rule 2>&1
        echo '=== ip route show table all ==='
        ip route show table all 2>&1
        echo '=== /proc/net/route ==='
        cat /proc/net/route 2>&1
        echo '=== /proc/net/ipv6_route ==='
        cat /proc/net/ipv6_route 2>&1
        echo '=== /proc/net/arp ==='
        cat /proc/net/arp 2>&1
    } > "$RUN_DIR/net.txt" 2>&1 || true

    /system/bin/dumpsys connectivity > "$RUN_DIR/connectivity.txt" 2>&1 || true
    /system/bin/dumpsys wifi > "$RUN_DIR/wifi.txt" 2>&1 || true
    /system/bin/dumpsys netd > "$RUN_DIR/netd.txt" 2>&1 || true

    /system/bin/logcat -d -b all -t 6000 > "$RUN_DIR/logcat.txt" 2>&1 || true
    /system/bin/logcat -d -b kernel -t 2000 > "$RUN_DIR/kernel-logcat.txt" 2>&1 || true
    dmesg > "$RUN_DIR/dmesg.txt" 2>&1 || true

    {
        echo '=== ping probes ==='
        for _t in $PING_TARGETS www.baidu.com; do
            echo "--- ping -c 1 -W 2 $_t"
            ping -c 1 -W 2 "$_t" 2>&1
            echo "exit=$?"
        done
        echo '=== wget probes ==='
        for _u in $HTTP_URLS; do
            echo "--- wget -T 4 -O /dev/null $_u"
            wget -T 4 -O /dev/null "$_u" 2>&1
            echo "exit=$?"
        done
    } > "$RUN_DIR/probes.txt" 2>&1 || true

    {
        echo '=== /data/adb/modules ==='
        ls -la /data/adb/modules 2>&1
        for _d in /data/adb/modules/*; do
            if [ -f "$_d/module.prop" ]; then
                echo "--- $_d/module.prop"
                cat "$_d/module.prop" 2>&1
            fi
        done
    } > "$RUN_DIR/modules.txt" 2>&1 || true

    if command -v gzip >/dev/null 2>&1; then
        for _f in logcat.txt kernel-logcat.txt connectivity.txt wifi.txt netd.txt dmesg.txt; do
            if [ -s "$RUN_DIR/$_f" ]; then
                gzip -f "$RUN_DIR/$_f" 2>/dev/null || true
            fi
        done
    fi

    log "diagnostics saved under $RUN_DIR"
}

try_wifi_toggle() {
    log "stage 1: toggling WiFi off/on"
    WIFI_DISABLED_BY_US=1
    if ! /system/bin/svc wifi disable >> "$SUMMARY" 2>&1; then
        /system/bin/cmd wifi set-wifi-enabled disabled >> "$SUMMARY" 2>&1 || true
    fi
    sleep 3

    /system/bin/svc wifi enable >> "$SUMMARY" 2>&1 || true
    sleep 2
    if ! wifi_enabled; then
        /system/bin/cmd wifi set-wifi-enabled enabled >> "$SUMMARY" 2>&1 || true
        sleep 2
    fi
    if wifi_enabled; then
        WIFI_DISABLED_BY_US=0
    fi

    log "waiting up to ${WIFI_RECOVER_WAIT}s for internet after WiFi toggle"
    if wait_for_internet "$WIFI_RECOVER_WAIT"; then
        log "stage 1 SUCCESS: internet restored after WiFi off/on"
        return 0
    fi
    log "stage 1 FAILED: still no internet after WiFi off/on"
    return 1
}

try_airplane_toggle() {
    if [ "$ALLOW_AIRPLANE_TOGGLE" != "1" ]; then
        log "stage 2 skipped: ALLOW_AIRPLANE_TOGGLE != 1"
        return 1
    fi

    log "stage 2: toggling airplane mode off/on"
    AIRPLANE_ENABLED_BY_US=1
    if ! /system/bin/cmd connectivity airplane-mode enable >> "$SUMMARY" 2>&1; then
        /system/bin/settings put global airplane_mode_on 1 >> "$SUMMARY" 2>&1 || true
        /system/bin/am broadcast -a android.intent.action.AIRPLANE_MODE --ez state true >> "$SUMMARY" 2>&1 || true
    fi
    sleep 4

    airplane_disable || true
    sleep 1
    if ! airplane_on; then
        AIRPLANE_ENABLED_BY_US=0
    fi

    log "waiting up to ${AIRPLANE_RECOVER_WAIT}s for internet after airplane toggle"
    if wait_for_internet "$AIRPLANE_RECOVER_WAIT"; then
        log "stage 2 SUCCESS: internet restored after airplane off/on"
        return 0
    fi
    log "stage 2 FAILED: still no internet after airplane off/on"
    return 1
}

# ---------------------------------------------------------------------------
# Main flow
# ---------------------------------------------------------------------------

if [ "$MODE" = "boot" ]; then
    _waited=0
    while [ "$(/system/bin/getprop sys.boot_completed 2>/dev/null | tr -d '\r\n ')" != "1" ] && [ "$_waited" -lt 60 ]; do
        sleep 2
        _waited=$((_waited + 2))
    done
    log "boot check started after waiting ${_waited}s for sys.boot_completed"

    if wait_for_internet "$STARTUP_WAIT"; then
        log "network is online; no repair needed"
        rotate_logs
        exit 0
    fi

    if airplane_on; then
        log "airplane mode is ON; skipping auto repair"
        rotate_logs
        exit 0
    fi

    if ! wifi_connected; then
        log "WiFi is not connected after ${STARTUP_WAIT}s; skipping auto repair"
        rotate_logs
        exit 0
    fi

    log "WiFi is connected but internet probes failed"
else
    log "manual check requested"
    if internet_ok; then
        log "network is online; no repair needed"
        rotate_logs
        exit 0
    fi
    if airplane_on; then
        log "airplane mode is ON; skipping repair"
        rotate_logs
        exit 0
    fi
    if ! wifi_enabled; then
        log "WiFi is disabled; skipping repair"
        rotate_logs
        exit 0
    fi
    _connected=no
    if wifi_connected; then
        _connected=yes
    fi
    log "internet probes failed (wifi connected=$_connected)"
fi

capture_diagnostics

if [ "$MODE" = "boot" ] && [ "$AUTO_FIX" != "1" ]; then
    log "AUTO_FIX is disabled; diagnostics only"
    rotate_logs
    exit 0
fi

if try_wifi_toggle; then
    log "RESULT: recovered by WiFi toggle"
    rotate_logs
    exit 0
fi

if try_airplane_toggle; then
    log "RESULT: recovered by airplane-mode toggle"
    rotate_logs
    exit 0
fi

log "RESULT: still offline after recovery attempts; use the system built-in reboot"
log "Diagnostic logs: $RUN_DIR"
rotate_logs
exit 0
