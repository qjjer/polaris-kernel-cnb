#!/system/bin/sh
# SukiSU/KernelSU Manager Action button: apply ZRAM config now, then show status.
MODDIR=${0%/*}
exec "$MODDIR/bin/zram.sh" action
