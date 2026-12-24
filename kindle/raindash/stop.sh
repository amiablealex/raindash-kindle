#!/bin/sh
# Stop the loop and hand the screen back to the Kindle UI.
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH
PID=/tmp/raindash.pid
[ -f "$PID" ] && kill "$(cat "$PID")" 2>/dev/null
rm -f "$PID"
echo 0 > /sys/devices/platform/mxc_rtc.0/wakeup_enable      # cancel the wake-up alarm
lipc-set-prop com.lab126.cmd wirelessEnable 1               # Wi-Fi is off between updates
lipc-set-prop com.lab126.powerd preventScreenSaver 0
lipc-set-prop com.lab126.pillow disableEnablePillow enable 2>/dev/null
echo "=== $(date) stopped" >> /mnt/us/extensions/raindash/debug.txt
