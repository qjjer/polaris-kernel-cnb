#!/system/bin/sh
# Runs once per normal boot (and on SukiSU/KernelSU soft reboot replay).
MODDIR=${0%/*}
exec "$MODDIR/bin/netfix.sh" boot
