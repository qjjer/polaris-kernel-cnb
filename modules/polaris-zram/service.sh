#!/system/bin/sh
# Late-start safety check: if post-fs-data could not enable zram, retry once.
MODDIR=${0%/*}
exec "$MODDIR/bin/zram.sh" ensure
