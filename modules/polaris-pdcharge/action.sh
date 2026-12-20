#!/system/bin/sh
# Manager Action: try applying the configured PDO now and show status.
MODDIR=${0%/*}
exec "$MODDIR/bin/pdcharge.sh" action
