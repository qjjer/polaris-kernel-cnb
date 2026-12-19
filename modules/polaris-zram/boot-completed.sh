#!/system/bin/sh
# Re-apply swappiness after vendor init/power scripts have run.
MODDIR=${0%/*}
exec "$MODDIR/bin/zram.sh" tune
