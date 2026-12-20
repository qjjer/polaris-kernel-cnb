#!/system/bin/sh
# Re-apply swappiness after vendor init/power scripts have run, and verify swap.
MODDIR=${0%/*}
exec "$MODDIR/bin/swapfile.sh" tune
