#!/system/bin/sh
ui_print "- Installing Polaris NetFix v0.1.0"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/boot-completed.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/bin/netfix.sh" 0 0 0755
