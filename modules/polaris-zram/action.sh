#!/system/bin/sh
# SukiSU/KernelSU Manager Action button: print current ZRAM/swap status.
MODDIR=${0%/*}
exec "$MODDIR/bin/zram.sh" status
