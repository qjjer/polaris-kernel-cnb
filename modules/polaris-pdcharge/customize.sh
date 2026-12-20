#!/system/bin/sh
ui_print "- Installing Polaris PDCharge v0.1.1"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/bin/pdcharge.sh" 0 0 0755
