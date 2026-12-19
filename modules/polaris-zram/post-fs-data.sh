#!/system/bin/sh
# Early boot: configure zram0 and enable swap before Android services start.
MODDIR=${0%/*}
exec "$MODDIR/bin/zram.sh" setup
