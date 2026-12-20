#!/system/bin/sh
# Polaris PDCharge v0.1.1 - experimental PD/PPS PDO selector for LineageOS polaris.
#
# The kernel already has PD 3.0 / PPS policy (drivers/usb/pd/policy_engine.c) and
# exposes /sys/class/usbpd/usbpd0/select_pdo. This userspace helper watches the
# PD contract and asks the kernel to select a fixed 9V PDO (or a PPS APDO).
#
# It does NOT implement the PD protocol itself and cannot exceed the kernel's
# limits: on the stock v1.0.0 kernel MAX_ALLOWED_APDO_UV is 5.8V; the PPS
# kernel variant raises it to 9V. Fixed PDOs are capped at 9V on both.

set -u
umask 077

PATH="/data/adb/ksu/bin:/system/bin:/vendor/bin:${PATH:-/sbin:/system/sbin:/system/bin:/system/xbin}"
export PATH

CMD="${1:-status}"
case "$CMD" in
    daemon|status|action|once) ;;
    *)
        echo "usage: $0 [daemon|status|action|once]" >&2
        exit 2
        ;;
esac

SELF_DIR=${0%/*}
MODDIR=$(cd "$SELF_DIR/.." 2>/dev/null && pwd)
STATE_DIR=/data/adb/polaris-pdcharge
CONFIG="$STATE_DIR/config"
LOG_DIR="$STATE_DIR/logs"
LOGFILE="$LOG_DIR/pdwatch.log"
PIDFILE="$STATE_DIR/daemon.pid"

# Defaults; /data/adb/polaris-pdcharge/config overrides.
ENABLE=1
MODE=fixed
PDO_INDEX=2
PPS_UV=9000000
PPS_UA=2000000
POLL_SECONDS=1
RETRY_SECONDS=5
MAX_LOG_BYTES=262144
KEEP_LOGS=15

mkdir -p "$STATE_DIR" "$LOG_DIR" || exit 1
chmod 0700 "$STATE_DIR" "$LOG_DIR" 2>/dev/null || true

if [ ! -f "$CONFIG" ] && [ -n "${MODDIR:-}" ] && [ -f "$MODDIR/config.example" ]; then
    cp "$MODDIR/config.example" "$CONFIG" 2>/dev/null || true
    chmod 0600 "$CONFIG" 2>/dev/null || true
fi
if [ -f "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
fi

case "$ENABLE" in 0|1) ;; *) ENABLE=1 ;; esac
case "$MODE" in fixed|pps) ;; *) MODE=fixed ;; esac
case "$PDO_INDEX" in ''|*[!0-9]*) PDO_INDEX=2 ;; esac
if [ "$PDO_INDEX" -lt 1 ]; then PDO_INDEX=1; fi
if [ "$PDO_INDEX" -gt 7 ]; then PDO_INDEX=7; fi
case "$PPS_UV" in ''|*[!0-9]*) PPS_UV=9000000 ;; esac
case "$PPS_UA" in ''|*[!0-9]*) PPS_UA=2000000 ;; esac
case "$POLL_SECONDS" in ''|*[!0-9]*) POLL_SECONDS=1 ;; esac
if [ "$POLL_SECONDS" -lt 1 ]; then POLL_SECONDS=1; fi
case "$RETRY_SECONDS" in ''|*[!0-9]*) RETRY_SECONDS=5 ;; esac
if [ "$RETRY_SECONDS" -lt 1 ]; then RETRY_SECONDS=1; fi
case "$MAX_LOG_BYTES" in ''|*[!0-9]*) MAX_LOG_BYTES=262144 ;; esac
case "$KEEP_LOGS" in ''|*[!0-9]*) KEEP_LOGS=15 ;; esac

USB_PSY=/sys/class/power_supply/usb
USBPD_DIR=/sys/class/usbpd/usbpd0
if [ ! -d "$USBPD_DIR" ]; then
    for _d in /sys/class/usbpd/usbpd*; do
        if [ -d "$_d" ]; then
            USBPD_DIR=$_d
            break
        fi
    done
fi

read_val() {
    cat "$1" 2>/dev/null | tr -d '\r\n'
}

log() {
    _ts=$(date '+%Y-%m-%d %H:%M:%S')
    echo "$_ts [pdcharge] $*" >> "$LOGFILE" 2>/dev/null || true
}

rotate_log() {
    [ -f "$LOGFILE" ] || return 0
    _sz=$(wc -c < "$LOGFILE" 2>/dev/null | tr -d ' \r\n')
    case "$_sz" in ''|*[!0-9]*) return 0 ;; esac
    if [ "$_sz" -gt "$MAX_LOG_BYTES" ]; then
        mv -f "$LOGFILE" "$LOGFILE.1" 2>/dev/null || true
        : > "$LOGFILE" 2>/dev/null || true
    fi
}

print_config() {
    echo "config: ENABLE=$ENABLE MODE=$MODE PDO_INDEX=$PDO_INDEX PPS_UV=$PPS_UV PPS_UA=$PPS_UA"
    echo "        POLL_SECONDS=$POLL_SECONDS RETRY_SECONDS=$RETRY_SECONDS"
    echo "usbpd dir: $USBPD_DIR"
}

apply_selection() {
    if [ ! -d "$USBPD_DIR" ] || [ ! -w "$USBPD_DIR/select_pdo" ]; then
        log "FAIL: $USBPD_DIR/select_pdo is missing or not writable"
        return 2
    fi
    _online=$(read_val "$USB_PSY/online")
    if [ "$_online" != "1" ]; then
        log "FAIL: usb online=$_online (charger not present)"
        return 3
    fi
    _contract=$(read_val "$USBPD_DIR/contract")
    if [ "$_contract" != "explicit" ]; then
        log "FAIL: contract=$_contract (not explicit yet)"
        return 4
    fi
    _src=$(read_val "$USBPD_DIR/src_cap_id")
    case "$_src" in
        ''|*[!0-9]*)
            log "FAIL: invalid src_cap_id='$_src'"
            return 5
            ;;
    esac
    if [ "$_src" = "0" ]; then
        log "FAIL: src_cap_id=0 (no source capabilities yet)"
        return 5
    fi

    if [ "$MODE" = "pps" ]; then
        _req="$_src $PDO_INDEX $PPS_UV $PPS_UA"
    else
        _req="$_src $PDO_INDEX"
    fi
    log "request: select_pdo <- '$_req' (src_cap_id=$_src, mode=$MODE, pdo=$PDO_INDEX)"

    _errfile="$STATE_DIR/last_select.err"
    : > "$_errfile" 2>/dev/null || true
    if ! printf '%s\n' "$_req" > "$USBPD_DIR/select_pdo" 2>"$_errfile"; then
        _err=$(tr '\n' ' ' < "$_errfile" 2>/dev/null)
        log "FAIL: select_pdo write failed: $_err"
        return 1
    fi

    sleep 1
    _v=$(read_val "$USB_PSY/voltage_now")
    _i=$(read_val "$USB_PSY/current_now")
    _rdo=$(cat "$USBPD_DIR/rdo_h" 2>/dev/null | tr '\n' ' ' | cut -c1-420)
    log "selected: usb_voltage_now=$_v usb_current_now=$_i rdo=($_rdo)"
    return 0
}

print_status() {
    echo "===== Polaris PDCharge status ====="
    print_config
    echo "--- usb power supply ---"
    for _f in online type real_type pd_active pd_current_max pd_voltage_max current_max input_current_settled voltage_now voltage_max quick_charge_type; do
        echo "$_f=$(read_val "$USB_PSY/$_f")"
    done
    echo "--- battery ---"
    for _f in status current_now voltage_now temperature charge_control_limit; do
        echo "$_f=$(read_val "/sys/class/power_supply/battery/$_f")"
    done
    if [ -d "$USBPD_DIR" ]; then
        echo "--- usbpd ---"
        echo "contract=$(read_val "$USBPD_DIR/contract")"
        echo "src_cap_id=$(read_val "$USBPD_DIR/src_cap_id")"
        echo "rdo_h:"
        cat "$USBPD_DIR/rdo_h" 2>/dev/null
        echo "pdo_h:"
        cat "$USBPD_DIR/pdo_h" 2>/dev/null
        if [ "$(read_val "$USBPD_DIR/contract")" = "explicit" ]; then
            echo "get_pps_status=$(read_val "$USBPD_DIR/get_pps_status")"
        fi
    else
        echo "usbpd: $USBPD_DIR not present"
    fi
    echo "--- recent pdwatch.log ---"
    if [ -f "$LOGFILE" ]; then
        tail -n 45 "$LOGFILE" 2>/dev/null
    else
        echo "(no log yet)"
    fi
}

rotate_run_logs() {
    # Keep a handful of old pdwatch.log rotations (pdwatch.log.1 etc are not used
    # for run directories; this is only future-proof housekeeping).
    :
}

daemon_loop() {
    echo "$$" > "$PIDFILE" 2>/dev/null || true
    trap 'rm -f "$PIDFILE" 2>/dev/null || true' 0 1 2 15
    rotate_log
    log "daemon started pid=$$ ENABLE=$ENABLE MODE=$MODE PDO_INDEX=$PDO_INDEX"
    _last_state=""
    _last_src=""
    _next_try=0
    _loops=0
    while :; do
        _online=$(read_val "$USB_PSY/online")
        _contract=$(read_val "$USBPD_DIR/contract" 2>/dev/null)
        _src=$(read_val "$USBPD_DIR/src_cap_id" 2>/dev/null)
        if [ "$_online" = "1" ] && [ "$_contract" = "explicit" ]; then
            _state="online=1 contract=explicit src=$_src"
            if [ "$_state" != "$_last_state" ]; then
                log "PD state: $_state"
                if [ -r "$USBPD_DIR/pdo_h" ]; then
                    log "pdo_h: $(tr '\n' '|' < "$USBPD_DIR/pdo_h" 2>/dev/null)"
                fi
                _last_state=$_state
                _last_src=""
            fi
            if [ "$ENABLE" = "1" ]; then
                if [ "$_src" != "$_last_src" ]; then
                    _now=$(date +%s)
                    if [ "$_now" -ge "$_next_try" ] 2>/dev/null; then
                        if apply_selection; then
                            _last_src=$_src
                        else
                            _next_try=$((_now + RETRY_SECONDS))
                        fi
                    fi
                fi
            else
                _last_src=$_src
            fi
        else
            _state="online=$_online contract=$_contract"
            if [ "$_state" != "$_last_state" ]; then
                log "PD state: $_state"
                _last_state=$_state
            fi
            _last_src=""
            _next_try=0
        fi
        _loops=$((_loops + 1))
        if [ "$_loops" -ge 60 ]; then
            rotate_log
            _loops=0
        fi
        sleep "$POLL_SECONDS"
    done
}

case "$CMD" in
    daemon)
        daemon_loop
        ;;
    once)
        apply_selection
        ;;
    action)
        apply_selection
        print_status
        ;;
    status)
        print_status
        ;;
esac
