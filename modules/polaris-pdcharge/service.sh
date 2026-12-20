#!/system/bin/sh
# Start the PD/PPS watcher daemon at late_start.
MODDIR=${0%/*}
STATE_DIR=/data/adb/polaris-pdcharge
LOG_DIR="$STATE_DIR/logs"
PIDFILE="$STATE_DIR/daemon.pid"

mkdir -p "$LOG_DIR" 2>/dev/null || exit 0
chmod 0700 "$STATE_DIR" "$LOG_DIR" 2>/dev/null || true

# Avoid duplicate daemons if service.sh is invoked more than once.
if [ -f "$PIDFILE" ]; then
    _old=$(cat "$PIDFILE" 2>/dev/null | tr -d ' \r\n')
    case "$_old" in
        ''|*[!0-9]*) ;;
        *)
            if kill -0 "$_old" 2>/dev/null && grep -q 'pdcharge' "/proc/$_old/cmdline" 2>/dev/null; then
                exit 0
            fi
            ;;
    esac
fi

if command -v nohup >/dev/null 2>&1; then
    nohup "$MODDIR/bin/pdcharge.sh" daemon >/dev/null 2>&1 &
else
    "$MODDIR/bin/pdcharge.sh" daemon >/dev/null 2>&1 &
fi
