#!/system/bin/sh
# Late-start: create (if needed) and enable the swapfile every boot.
MODDIR=${0%/*}
exec "$MODDIR/bin/swapfile.sh" setup
