#!/system/bin/sh
# SukiSU/KernelSU Manager Action button: apply swapfile config now, then show status.
MODDIR=${0%/*}
exec "$MODDIR/bin/swapfile.sh" action
