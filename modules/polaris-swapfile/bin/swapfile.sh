#!/system/bin/sh
# Polaris SwapFile v0.1.0
# Creates a swapfile, attaches it to a free loop device, and enables it on every boot.
# For Xiaomi MIX 2S (polaris) LineageOS 22.2 / Linux 4.9.337.
#
# Note: /system/bin/sh (mksh) on this device uses 32-bit signed arithmetic.
# All byte-count arithmetic here is done with decimal strings, never shell math.

set -u
umask 077

PATH="/data/adb/ksu/bin:/system/bin:/vendor/bin:${PATH:-/sbin:/system/sbin:/system/bin:/system/xbin}"
export PATH

MODE="${1:-setup}"
case "$MODE" in
    setup|tune|manual|status|action) ;;
    *)
        echo "usage: $0 [setup|tune|manual|status|action]" >&2
        exit 2
        ;;
esac

SELF_DIR=${0%/*}
MODDIR=$(cd "$SELF_DIR/.." 2>/dev/null && pwd)
STATE_DIR=/data/adb/polaris-swapfile
CONFIG="$STATE_DIR/config"
LOG_DIR="$STATE_DIR/logs"

# Defaults; /data/adb/polaris-swapfile/config overrides.
SWAPFILE_PATH=/data/vendor/swap/swapfile
SWAPFILE_MB=4096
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

case "$SWAPFILE_PATH" in
    /*) ;;
    *) SWAPFILE_PATH=/data/vendor/swap/swapfile ;;
esac
case "$SWAPFILE_PATH" in
    */) SWAPFILE_PATH=${SWAPFILE_PATH%/} ;;
esac
case "$SWAPFILE_MB" in ''|*[!0-9]*) SWAPFILE_MB=4096 ;; esac
case "$SWAPPINESS" in ''|*[!0-9]*) SWAPPINESS=100 ;; esac
case "$SWAP_PRIORITY" in ''|*[!0-9]*) SWAP_PRIORITY=100 ;; esac
case "$KEEP_LOGS" in ''|*[!0-9]*) KEEP_LOGS=15 ;; esac
if [ "$SWAPFILE_MB" -lt 128 ]; then
    SWAPFILE_MB=128
fi
if [ "$SWAPFILE_MB" -gt 16384 ]; then
    SWAPFILE_MB=16384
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
LOSETUP=$(find_tool losetup)
FALLOCATE=$(find_tool fallocate)
STAT=$(find_tool stat)
DD=$(find_tool dd)

read_uint() {
    _raw=$(cat "$1" 2>/dev/null | tr -d ' \r\n')
    case "$_raw" in
        ''|*[!0-9]*) echo 0 ;;
        *) echo "$_raw" ;;
    esac
}

# x2 twenty times === x1048576, without ever exceeding 32-bit shell arithmetic.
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

file_size() {
    _s=$("$STAT" -c %s "$1" 2>/dev/null | tr -d ' \r\n')
    case "$_s" in
        ''|*[!0-9]*)
            _s=$(wc -c < "$1" 2>/dev/null | tr -d ' \r\n')
            ;;
    esac
    case "$_s" in
        ''|*[!0-9]*) echo 0 ;;
        *) echo "$_s" ;;
    esac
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

# Print the loop device currently backed by our swapfile, if any.
find_our_loop() {
    # shellcheck disable=SC2045
    for _b in $(ls -1d /sys/block/loop*/loop/backing_file 2>/dev/null); do
        [ -r "$_b" ] || continue
        _bf=$(cat "$_b" 2>/dev/null | tr -d '\r\n')
        case "$_bf" in
            "$SWAPFILE_PATH"|"${SWAPFILE_PATH#/}")
                _n=${_b#/sys/block/}
                _n=${_n%%/*}
                if [ -e "/dev/block/$_n" ]; then
                    echo "/dev/block/$_n"
                elif [ -e "/dev/$_n" ]; then
                    echo "/dev/$_n"
                fi
                return 0
                ;;
        esac
    done
    return 1
}

find_free_loop() {
    _from_losetup=$("$LOSETUP" -f 2>/dev/null | head -n 1 | tr -d ' \r\n')
    case "$_from_losetup" in
        /dev/*)
            if [ -e "$_from_losetup" ]; then
                echo "$_from_losetup"
                return 0
            fi
            ;;
    esac
    # Fallback: scan sysfs for an unattached loop device.
    # shellcheck disable=SC2045
    for _b in $(ls -1d /sys/block/loop* 2>/dev/null); do
        [ -d "$_b" ] || continue
        _bf="$_b/loop/backing_file"
        [ -r "$_bf" ] || continue
        if [ -z "$(cat "$_bf" 2>/dev/null | tr -d '\r\n')" ]; then
            _n=${_b##*/}
            if [ -e "/dev/block/$_n" ]; then
                echo "/dev/block/$_n"
                return 0
            elif [ -e "/dev/$_n" ]; then
                echo "/dev/$_n"
                return 0
            fi
        fi
    done
    # Last resort: let losetup create/attach the device it advertised.
    case "$_from_losetup" in
        /dev/*)
            echo "$_from_losetup"
            return 0
            ;;
    esac
    return 1
}

detach_loop() {
    _l=$1
    [ -n "$_l" ] || return 0
    if "$LOSETUP" -d "$_l" > "$RUN_DIR/losetup-detach.log" 2>&1; then
        log "detached old loop device $_l"
    else
        log "WARN: losetup -d $_l failed: $(cat "$RUN_DIR/losetup-detach.log" 2>/dev/null)"
    fi
}

attach_loop() {
    _l=$(find_free_loop 2>/dev/null) || _l=""
    if [ -z "$_l" ]; then
        log "FAIL: no free loop device found"
        return 1
    fi
    if ! "$LOSETUP" "$_l" "$SWAPFILE_PATH" > "$RUN_DIR/losetup.log" 2>&1; then
        log "FAIL: losetup $_l $SWAPFILE_PATH failed: $(cat "$RUN_DIR/losetup.log" 2>/dev/null)"
        return 1
    fi
    LOOP_DEV="$_l"
    log "attached $SWAPFILE_PATH to loop device $_l"
    return 0
}

create_swapfile() {
    _desired=$1
    _dir=${SWAPFILE_PATH%/*}
    [ -n "$_dir" ] || _dir=/
    if [ ! -d "$_dir" ]; then
        mkdir -p "$_dir" 2>/dev/null || {
            log "FAIL: cannot create directory $_dir"
            return 1
        }
    fi
    _tmp="${SWAPFILE_PATH}.new.$$"
    rm -f "$_tmp" 2>/dev/null || true

    log "creating swapfile: ${SWAPFILE_MB} MB at $SWAPFILE_PATH (fallocate first, dd fallback)"
    OK=0
    if "$FALLOCATE" -l "${SWAPFILE_MB}M" "$_tmp" > "$RUN_DIR/fallocate.log" 2>&1; then
        _sz=$(file_size "$_tmp")
        if [ "$_sz" = "$_desired" ]; then
            OK=1
        else
            log "fallocate produced size $_sz, expected $_desired; falling back to dd"
        fi
    else
        log "fallocate failed: $(cat "$RUN_DIR/fallocate.log" 2>/dev/null); falling back to dd"
    fi

    if [ "$OK" != "1" ]; then
        rm -f "$_tmp" 2>/dev/null || {
            log "FAIL: cannot remove partial $_tmp"
            return 1
        }
        if ! "$DD" if=/dev/zero of="$_tmp" bs=1M count="$SWAPFILE_MB" > "$RUN_DIR/dd.log" 2>&1; then
            log "FAIL: dd could not create swapfile"
            cat "$RUN_DIR/dd.log" >> "$SUMMARY" 2>/dev/null || true
            rm -f "$_tmp" 2>/dev/null || true
            return 1
        fi
        _sz=$(file_size "$_tmp")
        if [ "$_sz" != "$_desired" ]; then
            log "FAIL: dd produced size $_sz, expected $_desired"
            rm -f "$_tmp" 2>/dev/null || true
            return 1
        fi
    fi

    chmod 0600 "$_tmp" 2>/dev/null || true
    if ! mv -f "$_tmp" "$SWAPFILE_PATH" 2>"$RUN_DIR/mv.err"; then
        log "FAIL: cannot move swapfile into place: $(cat "$RUN_DIR/mv.err" 2>/dev/null)"
        rm -f "$_tmp" 2>/dev/null || true
        return 1
    fi
    log "swapfile created: $(file_size "$SWAPFILE_PATH") bytes"
    return 0
}

configure_swapfile() {
    _force=$1
    _desired=$(mb_to_bytes "$SWAPFILE_MB")
    _active_loop=$(find_our_loop 2>/dev/null) || _active_loop=""
    _is_active=0
    if [ -n "$_active_loop" ] && grep -Fq "$_active_loop" /proc/swaps 2>/dev/null; then
        _is_active=1
    fi
    _cur_size=0
    if [ -f "$SWAPFILE_PATH" ]; then
        _cur_size=$(file_size "$SWAPFILE_PATH")
    fi

    log "configure start: path=$SWAPFILE_PATH, target=${SWAPFILE_MB} MB ($_desired bytes), force=$_force, file=${_cur_size} bytes, loop=${_active_loop:-none}, active=$_is_active"

    if grep -q 'zram0' /proc/swaps 2>/dev/null; then
        log "WARN: zram0 is active in /proc/swaps; uninstall/disable Polaris ZRAM and reboot"
    fi

    # 1. Already active on a loop device backed by our swapfile?
    if [ "$_is_active" = "1" ]; then
        if [ "$_cur_size" = "$_desired" ]; then
            log "swapfile already active on $_active_loop with desired size (${SWAPFILE_MB} MB)"
            apply_swappiness || true
            return 0
        fi
        if [ "$_force" != "1" ]; then
            log "swapfile active with different size (${_cur_size} bytes, desired ${_desired}); leaving untouched (FORCE_RECONFIG=$FORCE_RECONFIG)"
            apply_swappiness || true
            return 0
        fi
        log "reconfiguring active swapfile on $_active_loop: ${_cur_size} bytes -> ${_desired} bytes"
        if ! "$SWAPOFF" "$_active_loop" > "$RUN_DIR/swapoff.log" 2>&1; then
            log "FAIL: swapoff $_active_loop failed; refusing to touch active swap"
            cat "$RUN_DIR/swapoff.log" >> "$SUMMARY" 2>/dev/null || true
            return 1
        fi
        detach_loop "$_active_loop"
        _is_active=0
    fi

    # 2. Any stale association of this file with a loop device (not active)?
    _stale=$(find_our_loop 2>/dev/null) || _stale=""
    if [ -n "$_stale" ]; then
        detach_loop "$_stale"
    fi

    # 3. Ensure the backing file exists and has the desired size.
    _cur_size=0
    if [ -f "$SWAPFILE_PATH" ]; then
        _cur_size=$(file_size "$SWAPFILE_PATH")
    fi
    if [ -f "$SWAPFILE_PATH" ] && [ "$_cur_size" != "$_desired" ]; then
        if [ "$_force" != "1" ]; then
            log "FAIL: existing swapfile size $_cur_size != desired $_desired and FORCE_RECONFIG=$FORCE_RECONFIG; not modifying it"
            return 1
        fi
        log "recreating swapfile: old size $_cur_size bytes -> ${SWAPFILE_MB} MB"
        rm -f "$SWAPFILE_PATH" 2>/dev/null || {
            log "FAIL: cannot remove old swapfile $SWAPFILE_PATH"
            return 1
        }
        _cur_size=0
    fi
    if [ ! -f "$SWAPFILE_PATH" ]; then
        if ! create_swapfile "$_desired"; then
            return 1
        fi
    fi
    chmod 0600 "$SWAPFILE_PATH" 2>/dev/null || true

    # 4. Attach to a loop device, format as swap, enable.
    LOOP_DEV=""
    if ! attach_loop; then
        return 1
    fi

    if ! "$MKSWAP" "$LOOP_DEV" > "$RUN_DIR/mkswap.log" 2>&1; then
        log "FAIL: mkswap $LOOP_DEV failed"
        cat "$RUN_DIR/mkswap.log" >> "$SUMMARY" 2>/dev/null || true
        detach_loop "$LOOP_DEV"
        return 1
    fi

    if ! "$SWAPON" -p "$SWAP_PRIORITY" "$LOOP_DEV" > "$RUN_DIR/swapon.log" 2>&1; then
        # Some toybox/BusyBox builds may lack -p; fall back to default priority.
        if ! "$SWAPON" "$LOOP_DEV" > "$RUN_DIR/swapon.log" 2>&1; then
            log "FAIL: swapon $LOOP_DEV failed"
            cat "$RUN_DIR/swapon.log" >> "$SUMMARY" 2>/dev/null || true
            detach_loop "$LOOP_DEV"
            return 1
        fi
    fi

    if ! grep -Fq "$LOOP_DEV" /proc/swaps 2>/dev/null; then
        log "FAIL: swapon returned success but $LOOP_DEV is not in /proc/swaps"
        cat /proc/swaps >> "$SUMMARY" 2>/dev/null || true
        return 1
    fi

    apply_swappiness || true
    log "OK: swapfile enabled via $LOOP_DEV, file=${SWAPFILE_MB} MB (${_desired} bytes), priority=${SWAP_PRIORITY}"
    grep -F "$LOOP_DEV" /proc/swaps >> "$SUMMARY" 2>/dev/null || true
    return 0
}

print_status() {
    log "===== Polaris SwapFile status ====="
    log "config: path=$SWAPFILE_PATH, size=${SWAPFILE_MB} MB, swappiness=${SWAPPINESS}, priority=${SWAP_PRIORITY}, force_reconfig=${FORCE_RECONFIG}"
    if [ -f "$SWAPFILE_PATH" ]; then
        _cur=$(file_size "$SWAPFILE_PATH")
        _cur_mb=$(bytes_to_mb "$_cur")
        log "swapfile: exists, ${_cur} bytes (${_cur_mb} MB)"
    else
        log "swapfile: missing ($SWAPFILE_PATH)"
    fi
    _loop=$(find_our_loop 2>/dev/null) || _loop=""
    log "loop device for swapfile: ${_loop:-none}"
    log "vm.swappiness: $(cat /proc/sys/vm/swappiness 2>/dev/null || echo '?')"
    log "--- /proc/swaps ---"
    cat /proc/swaps 2>/dev/null
    cat /proc/swaps >> "$SUMMARY" 2>/dev/null || true
    log "logs: $LOG_DIR"
}

show_recent_boot_logs() {
    _shown=0
    echo "----- recent boot-stage logs (setup / tune) -----"
    # shellcheck disable=SC2045
    for _d in $(ls -1dt "$LOG_DIR"/* 2>/dev/null); do
        [ -d "$_d" ] || continue
        case "$_d" in
            *-setup-*|*-tune-*) ;;
            *) continue ;;
        esac
        [ "$_d" = "$RUN_DIR" ] && continue
        echo "--- $_d/summary.log ---"
        cat "$_d/summary.log" 2>/dev/null
        _shown=$((_shown + 1))
        [ "$_shown" -ge 3 ] && break
    done
    if [ "$_shown" -eq 0 ]; then
        echo "(no boot-stage logs found: service/boot-completed did not run, or logs are missing)"
    fi
}

rc=0
case "$MODE" in
    setup)
        configure_swapfile "$FORCE_RECONFIG" || rc=1
        ;;
    tune)
        _loop=$(find_our_loop 2>/dev/null) || _loop=""
        if [ -n "$_loop" ] && grep -Fq "$_loop" /proc/swaps 2>/dev/null; then
            apply_swappiness || true
            log "swapfile active on $_loop; swappiness tuned"
        else
            log "swapfile not active at boot-completed; running setup (no forced reset)"
            configure_swapfile 0 || rc=1
        fi
        ;;
    manual)
        configure_swapfile 1 || rc=1
        ;;
    action)
        configure_swapfile 1 || rc=1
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
