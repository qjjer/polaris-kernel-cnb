#!/system/bin/sh
# Polaris ZRAM v0.1.2
# Configures and starts zram0 (LZ4) on every boot for Xiaomi MIX 2S (polaris).
# Kernel requirement: CONFIG_ZRAM=y, CONFIG_CRYPTO_LZ4=y (present in v1.0.0 kernel).

set -u
umask 077

PATH="/data/adb/ksu/bin:/system/bin:/vendor/bin:${PATH:-/sbin:/system/sbin:/system/bin:/system/xbin}"
export PATH

MODE="${1:-setup}"
case "$MODE" in
    setup|ensure|tune|manual|status|action) ;;
    *)
        echo "usage: $0 [setup|ensure|tune|manual|status|action]" >&2
        exit 2
        ;;
esac

SELF_DIR=${0%/*}
MODDIR=$(cd "$SELF_DIR/.." 2>/dev/null && pwd)
STATE_DIR=/data/adb/polaris-zram
CONFIG="$STATE_DIR/config"
LOG_DIR="$STATE_DIR/logs"
SYS=/sys/block/zram0
ZRAM_DEV=/dev/block/zram0

# Defaults; /data/adb/polaris-zram/config overrides.
ZRAM_SIZE_MB=2048
COMP_ALGORITHM=lz4
SWAPPINESS=100
SWAP_PRIORITY=100
FORCE_RECONFIG=1
KEEP_LOGS=15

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

# Validate numeric settings; fall back to safe defaults for malformed values.
case "$ZRAM_SIZE_MB" in ''|*[!0-9]*) ZRAM_SIZE_MB=2048 ;; esac
case "$SWAPPINESS" in ''|*[!0-9]*) SWAPPINESS=100 ;; esac
case "$SWAP_PRIORITY" in ''|*[!0-9]*) SWAP_PRIORITY=100 ;; esac
case "$KEEP_LOGS" in ''|*[!0-9]*) KEEP_LOGS=15 ;; esac
if [ "$ZRAM_SIZE_MB" -lt 128 ]; then
    ZRAM_SIZE_MB=128
fi
if [ "$ZRAM_SIZE_MB" -gt 8192 ]; then
    ZRAM_SIZE_MB=8192
fi

RUN_DIR="$LOG_DIR/$(date +%Y%m%d-%H%M%S)-${MODE}-$$"
mkdir -p "$RUN_DIR" || exit 1
SUMMARY="$RUN_DIR/summary.log"
: > "$SUMMARY"

log() {
    _ts=$(date '+%Y-%m-%d %H:%M:%S')
    echo "$_ts [$MODE] $*"
    echo "$_ts [$MODE] $*" >> "$SUMMARY"
}

find_tool() {
    if [ -x "/system/bin/$1" ]; then
        echo "/system/bin/$1"
    else
        command -v "$1" 2>/dev/null || echo "$1"
    fi
}

MKSWAP=$(find_tool mkswap)
SWAPON=$(find_tool swapon)
SWAPOFF=$(find_tool swapoff)

read_uint() {
    _raw=$(cat "$1" 2>/dev/null | tr -d ' \r\n')
    case "$_raw" in
        ''|*[!0-9]*) echo 0 ;;
        *) echo "$_raw" ;;
    esac
}

# Android's /system/bin/sh (mksh) uses 32-bit signed shell arithmetic on this
# device: 2048 * 1048576 overflows to -2147483648. Compute the byte value with
# decimal-string doubling (x2, 20 times = x1048576) instead of shell math.
reverse_str() {
    _in=$1
    _rev=""
    while [ -n "$_in" ]; do
        _ch=${_in%"${_in#?}"}
        _in=${_in#?}
        _rev="$_ch$_rev"
    done
    echo "$_rev"
}

mb_to_bytes() {
    _digits=$1
    _n=0
    while [ "$_n" -lt 20 ]; do
        _rev=$(reverse_str "$_digits")
        _carry=0
        _out=""
        while [ -n "$_rev" ]; do
            _ch=${_rev%"${_rev#?}"}
            _rev=${_rev#?}
            _v=$((_ch * 2 + _carry))
            _out="$_out$((_v % 10))"
            _carry=$((_v / 10))
        done
        if [ "$_carry" -gt 0 ]; then
            _out="$_out$_carry"
        fi
        _digits=$(reverse_str "$_out")
        _n=$((_n + 1))
    done
    echo "$_digits"
}

halve_str() {
    _rest=$1
    _out=""
    _carry=0
    while [ -n "$_rest" ]; do
        _ch=${_rest%"${_rest#?}"}
        _rest=${_rest#?}
        _v=$((_carry * 10 + _ch))
        _out="$_out$((_v / 2))"
        _carry=$((_v % 2))
    done
    while [ "${_out#0}" != "$_out" ]; do
        _out=${_out#0}
    done
    [ -z "$_out" ] && _out=0
    echo "$_out"
}

bytes_to_mb() {
    _b=$1
    _n=0
    while [ "$_n" -lt 20 ]; do
        _b=$(halve_str "$_b")
        _n=$((_n + 1))
    done
    echo "$_b"
}

algo_ok() {
    grep -q "\[$COMP_ALGORITHM\]" "$SYS/comp_algorithm" 2>/dev/null
}

zram_active() {
    grep -q 'zram0' /proc/swaps 2>/dev/null
}

resolve_dev() {
    if [ -e /dev/block/zram0 ]; then
        ZRAM_DEV=/dev/block/zram0
        return 0
    fi
    if [ -e /dev/zram0 ]; then
        ZRAM_DEV=/dev/zram0
        return 0
    fi
    if [ -r "$SYS/dev" ]; then
        _dev=$(tr -d ' \r\n' < "$SYS/dev" 2>/dev/null)
        _maj=${_dev%%:*}
        _min=${_dev##*:}
        case "$_maj" in ''|*[!0-9]*) return 1 ;; esac
        case "$_min" in ''|*[!0-9]*) return 1 ;; esac
        mkdir -p /dev/block 2>/dev/null || true
        if mknod /dev/block/zram0 b "$_maj" "$_min" 2>/dev/null; then
            chmod 0660 /dev/block/zram0 2>/dev/null || true
            ZRAM_DEV=/dev/block/zram0
            log "created missing device node $ZRAM_DEV ($_dev)"
            return 0
        fi
    fi
    return 1
}

apply_swappiness() {
    _old=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo '?')
    if echo "$SWAPPINESS" > /proc/sys/vm/swappiness 2>/dev/null; then
        _new=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo '?')
        log "swappiness: $_old -> $_new"
        return 0
    fi
    log "WARN: failed to write /proc/sys/vm/swappiness"
    return 1
}

rotate_logs() {
    _n=0
    # Log directory names are fixed-format timestamps (no spaces); newest first.
    # shellcheck disable=SC2045
    for _d in $(ls -1dt "$LOG_DIR"/* 2>/dev/null); do
        [ -d "$_d" ] || continue
        _n=$((_n + 1))
        if [ "$_n" -gt "$KEEP_LOGS" ]; then
            rm -rf "$_d"
        fi
    done
}

configure_zram() {
    _force=$1
    _desired=$(mb_to_bytes "$ZRAM_SIZE_MB")

    log "configure start: sysfs=$([ -d "$SYS" ] && echo present || echo missing), target=${ZRAM_SIZE_MB} MB / $COMP_ALGORITHM / force=$_force"

    if [ ! -d "$SYS" ]; then
        log "zram0 sysfs not ready, trying modprobe..."
        modprobe zram num_devices=1 >/dev/null 2>&1 || true
        sleep 1
    fi
    if [ ! -d "$SYS" ]; then
        log "FAIL: $SYS does not exist (CONFIG_ZRAM missing?)"
        return 1
    fi
    if ! resolve_dev; then
        log "FAIL: cannot find or create /dev/block/zram0"
        return 1
    fi

    _cur_size=$(read_uint "$SYS/disksize")

    if zram_active; then
        if [ "$_cur_size" = "$_desired" ] && algo_ok; then
            log "zram0 already active with desired config (${ZRAM_SIZE_MB} MB, $COMP_ALGORITHM)"
            apply_swappiness || true
            return 0
        fi
        if [ "$_force" != "1" ]; then
            log "zram0 already active with different config: size=${_cur_size} bytes, desired=${ZRAM_SIZE_MB} MB (${_desired} bytes), algorithm=$(cat "$SYS/comp_algorithm" 2>/dev/null)"
            log "leaving existing zram0 untouched (FORCE_RECONFIG=$FORCE_RECONFIG; ensure mode never resets active swap)"
            apply_swappiness || true
            return 0
        fi
        log "reconfiguring active zram0: size=${_cur_size} bytes -> ${ZRAM_SIZE_MB} MB (${_desired} bytes)"
        if ! "$SWAPOFF" "$ZRAM_DEV" > "$RUN_DIR/swapoff.log" 2>&1; then
            log "FAIL: swapoff $ZRAM_DEV failed; refusing to reset active swap"
            cat "$RUN_DIR/swapoff.log" >> "$SUMMARY" 2>/dev/null || true
            return 1
        fi
        _cur_size=$(read_uint "$SYS/disksize")
    fi

    if [ "$_cur_size" != "0" ]; then
        if ! echo 1 > "$SYS/reset" 2>"$RUN_DIR/reset.err"; then
            log "FAIL: zram0 reset failed: $(cat "$RUN_DIR/reset.err" 2>/dev/null)"
            return 1
        fi
    fi

    if ! echo "$COMP_ALGORITHM" > "$SYS/comp_algorithm" 2>"$RUN_DIR/comp.err"; then
        log "FAIL: cannot set compressor $COMP_ALGORITHM: $(cat "$RUN_DIR/comp.err" 2>/dev/null)"
        return 1
    fi
    if ! algo_ok; then
        log "FAIL: compressor not selected; zram0 comp_algorithm=$(cat "$SYS/comp_algorithm" 2>/dev/null)"
        return 1
    fi

    if ! echo "$_desired" > "$SYS/disksize" 2>"$RUN_DIR/disksize.err"; then
        log "FAIL: cannot write disksize=$_desired: $(cat "$RUN_DIR/disksize.err" 2>/dev/null)"
        return 1
    fi

    if ! "$MKSWAP" "$ZRAM_DEV" > "$RUN_DIR/mkswap.log" 2>&1; then
        log "FAIL: mkswap $ZRAM_DEV failed"
        cat "$RUN_DIR/mkswap.log" >> "$SUMMARY" 2>/dev/null || true
        return 1
    fi

    if ! "$SWAPON" -p "$SWAP_PRIORITY" "$ZRAM_DEV" > "$RUN_DIR/swapon.log" 2>&1; then
        # Some toybox/BusyBox builds may lack -p; fall back to default priority.
        if ! "$SWAPON" "$ZRAM_DEV" > "$RUN_DIR/swapon.log" 2>&1; then
            log "FAIL: swapon $ZRAM_DEV failed"
            cat "$RUN_DIR/swapon.log" >> "$SUMMARY" 2>/dev/null || true
            return 1
        fi
    fi

    if ! zram_active; then
        log "FAIL: swapon returned success but zram0 is not in /proc/swaps"
        cat /proc/swaps >> "$SUMMARY" 2>/dev/null || true
        return 1
    fi

    apply_swappiness || true
    log "OK: zram0 enabled, size=${ZRAM_SIZE_MB} MB, algorithm=${COMP_ALGORITHM}, priority=${SWAP_PRIORITY}"
    grep 'zram0' /proc/swaps >> "$SUMMARY" 2>/dev/null || true
    return 0
}

print_status() {
    log "===== Polaris ZRAM status ====="
    log "config: size=${ZRAM_SIZE_MB} MB, algorithm=${COMP_ALGORITHM}, swappiness=${SWAPPINESS}, priority=${SWAP_PRIORITY}, force_reconfig=${FORCE_RECONFIG}"
    if [ -d "$SYS" ]; then
        _cur=$(read_uint "$SYS/disksize")
        _cur_mb=$(bytes_to_mb "$_cur")
        log "zram0 disksize: ${_cur} bytes (${_cur_mb} MB)"
        log "comp_algorithm: $(cat "$SYS/comp_algorithm" 2>/dev/null)"
        _mm=$(cat "$SYS/mm_stat" 2>/dev/null || true)
        if [ -n "$_mm" ]; then
            log "mm_stat: $_mm"
        fi
    else
        log "FAIL: $SYS missing"
    fi
    log "vm.swappiness: $(cat /proc/sys/vm/swappiness 2>/dev/null || echo '?')"
    log "devices: $(ls -l /dev/block/zram0 /dev/zram0 2>/dev/null | tr '\n' ' ')"
    log "--- /proc/swaps ---"
    cat /proc/swaps 2>/dev/null
    cat /proc/swaps >> "$SUMMARY" 2>/dev/null || true
    log "logs: $LOG_DIR"
}

show_recent_boot_logs() {
    _shown=0
    echo "----- recent boot-stage logs (setup / ensure / tune) -----"
    # shellcheck disable=SC2045
    for _d in $(ls -1dt "$LOG_DIR"/* 2>/dev/null); do
        [ -d "$_d" ] || continue
        case "$_d" in
            *-setup-*|*-ensure-*|*-tune-*) ;;
            *) continue ;;
        esac
        [ "$_d" = "$RUN_DIR" ] && continue
        echo "--- $_d/summary.log ---"
        cat "$_d/summary.log" 2>/dev/null
        _shown=$((_shown + 1))
        [ "$_shown" -ge 3 ] && break
    done
    if [ "$_shown" -eq 0 ]; then
        echo "(no boot-stage logs found: post-fs-data/service/boot-completed did not run, or logs are missing)"
    fi
}

rc=0
case "$MODE" in
    setup)
        configure_zram "$FORCE_RECONFIG" || rc=1
        ;;
    ensure)
        # Never swapoff/reset an already-active zram0 at late_start.
        configure_zram 0 || rc=1
        ;;
    tune)
        if zram_active; then
            apply_swappiness || true
            log "zram0 active; swappiness tuned"
        else
            log "zram0 not active at boot-completed; running setup (no forced reset)"
            configure_zram 0 || rc=1
        fi
        ;;
    manual)
        configure_zram 1 || rc=1
        ;;
    action)
        configure_zram 1 || rc=1
        print_status
        if [ "$rc" -ne 0 ]; then
            show_recent_boot_logs
        fi
        ;;
    status)
        print_status
        show_recent_boot_logs
        ;;
esac

rotate_logs
exit "$rc"
