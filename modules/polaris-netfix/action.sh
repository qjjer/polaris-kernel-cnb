#!/system/bin/sh
# SukiSU/KernelSU Manager "Action" button: manual diagnostic + recovery.
MODDIR=${0%/*}
exec "$MODDIR/bin/netfix.sh" manual
