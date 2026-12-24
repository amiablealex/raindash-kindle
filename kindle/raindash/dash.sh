#!/bin/sh
# Rain dashboard loop for Kindle Touch (K5). Started by start.sh - don't run directly.
#
# On battery: wake, fetch the chart, draw it, sleep until the next one is due.
#             The server says how long to sleep (kindle.sleep, next to kindle.png).
# On a cable: stay awake and refresh every REFRESH_MIN minutes.
# After Start or a power button press it stays awake for AWAKE seconds, so you can
# reach the menu. It draws over the Kindle UI rather than stopping it.
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH
trap '' HUP

DIR=/mnt/us/extensions/raindash
. "$DIR/config.sh"

VERSION=5.2
AWAKE=${AWAKE:-120}             # seconds to stay awake after Start or a button press
SLEEP=${SLEEP:-1800}            # sleep length if the server doesn't say
FLAT=5                          # % - at or below this, ask to be charged and stop updating

IMG=/tmp/rain.png
LOG=$DIR/log.txt
ALARM=/sys/devices/platform/mxc_rtc.0/wakeup_enable     # write seconds, wakes from sleep
GAUGE=/sys/devices/system/yoshi_battery/yoshi_battery0  # battery gauge
echo $$ > /tmp/raindash.pid

log() {
    echo "$(date '+%F %T') $*" >> "$LOG"
    # keep the log small: trim to the last 300 lines once it passes 600
    if [ "$(wc -l < "$LOG")" -gt 600 ]; then
        tail -n 300 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
    fi
}
# For the log only. Time limits count sleeps instead, because the Kindle corrects its
# clock over Wi-Fi and it can jump mid-update.
now() { date +%s; }

# Read one register straight from the battery gauge chip. The usual battery files (and
# Amazon's battLevel) only update after 20 s awake, and we're rarely up that long, so
# they'd stay frozen. "battreg" picks the register. Never write to battreg_value.
reg() {
    [ -e "$GAUGE/battreg_value" ] || return
    echo "$1" > "$GAUGE/battreg"
    while read k v; do
        [ "$k" = "Value:" ] && echo $(($v))
    done < "$GAUGE/battreg_value"
}
reg16() {   # low byte, high byte
    lo=$(reg $1); hi=$(reg $2)
    echo $(( ${hi:-0} * 256 + ${lo:-0} ))
}
battery() {   # %, from the chip if we can, otherwise from Amazon's software
    b=$(reg 2c)
    if [ -z "$b" ] || [ "$b" -lt 0 ] || [ "$b" -gt 100 ]; then
        b=$(lipc-get-prop com.lab126.powerd battLevel 2>/dev/null | tr -cd '0-9')
    fi
    echo "$b"
}
gauge() { echo "$(battery)% $(( $(reg16 10 11) * 357 / 2000 )) mAh $(reg16 08 09) mV"; }
charging() { lipc-get-prop com.lab126.powerd isCharging 2>/dev/null | tr -cd '01'; }

wifi_off() { lipc-set-prop com.lab126.cmd wirelessEnable 0 2>/dev/null; }
wifi_on() {
    lipc-set-prop com.lab126.cmd wirelessEnable 1 2>/dev/null
    lipc-set-prop com.lab126.wifid enable 1 2>/dev/null
    i=0
    while [ "$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)" != "CONNECTED" ]; do
        [ $i -ge 45 ] && return 1
        i=$((i + 1)); sleep 1
    done
}

# download URL FILE - gives up after 20 s (wget's own -T doesn't cover connecting)
download() {
    rm -f "$2"
    wget -q -T 15 -O "$2" "$1" &
    p=$!; i=0
    while kill -0 $p 2>/dev/null; do
        [ $i -ge 20 ] && kill $p 2>/dev/null
        i=$((i + 1)); sleep 1
    done
    [ -s "$2" ]
}

# Get the chart, then how long to sleep. The query string is the heartbeat: the
# server logs it and draws the battery level. A whole PNG ends with "IEND".
update() {
    wifi_on || return 1
    URL="$IMAGE_URL?bat=$(battery)&chg=$(charging)&v=$VERSION"
    download "$URL" "$IMG.new" || download "$URL" "$IMG.new"
    tail -c 8 "$IMG.new" 2>/dev/null | grep -q IEND || return 1
    mv "$IMG.new" "$IMG"
    download "${IMAGE_URL%/*}/kindle.sleep" /tmp/raindash.sleep
    n=$(tr -cd '0-9' < /tmp/raindash.sleep 2>/dev/null)
    [ "${n:-0}" -ge 60 ] && [ "$n" -le 43200 ] && secs=$n
    return 0
}

# Stay awake for up to $1 seconds. Returns early if the cable goes in or out.
stay_awake() {
    i=0
    while [ $i -lt "$1" ]; do
        [ "$(charging)" != "$chg" ] && return
        i=$((i + 5)); sleep 5
    done
}

# Set the wake-up alarm for $1 seconds from now. Fails if it didn't take.
set_alarm() {
    echo 0 > "$ALARM"
    echo "$1" > "$ALARM"
    a=$(cat "$ALARM" 2>/dev/null)
    [ "${a:-0}" -gt 0 ]
}

# Take the screen back if a button press put Amazon's screensaver up.
reclaim() {
    [ "$(lipc-get-prop com.lab126.powerd state 2>/dev/null)" = "active" ] && return
    lipc-set-prop com.lab126.powerd wakeUp 1 2>/dev/null
    sleep 2
}

# Sleep for $1 seconds; carries on from here after waking. "early" counts wakes in a
# row that weren't the alarm (power button, cable). Never sleeps without an alarm.
suspend() {
    before=$(gauge); t0=$(now)
    try=1
    until set_alarm "$1" && sync && echo mem > /sys/power/state; do
        if [ $try -ge 3 ]; then
            log "could not sleep, waiting awake instead"
            early=0; stay_awake "$1"; return
        fi
        try=$((try + 1)); sleep 5
    done
    slept=$(( $(now) - t0 ))
    if [ $slept -lt $(($1 - 30)) ]; then early=$((early + 1)); else early=0; fi
    log "slept ${slept}s of ${1}s, battery $before -> $(gauge)"
}

log "started v$VERSION"
sleep 3   # let KUAL close and the library finish drawing first
early=1; fails=0; flat=0

while true; do
    # If Amazon's software puts the Kindle to sleep mid-update, this wakes it again.
    set_alarm 900
    # Re-assert every cycle: Home, sleep/wake etc. can switch these back.
    lipc-set-prop com.lab126.powerd preventScreenSaver 1
    reclaim
    lipc-set-prop com.lab126.pillow disableEnablePillow disable 2>/dev/null

    chg=$(charging); bat=$(battery); secs=$SLEEP; show=$IMG; t1=$(now)
    [ "$chg" = 1 ] || [ "${bat:-100}" -gt $((FLAT + 5)) ] && flat=0

    if [ $flat = 0 ]; then
        if update; then
            fails=0; result=ok
        else
            # keep the last good chart on screen; its "updated" time shows it's stale
            fails=$((fails + 1)); result="fetch failed"
            [ $fails -ge 4 ] && secs=7200          # long outage: stop trying so hard
        fi
        log "$result in $(( $(now) - t1 ))s, battery $(gauge), cable ${chg:-?}"
        if [ "$chg" != 1 ] && [ "${bat:-100}" -le $FLAT ]; then
            flat=1; log "battery flat, asking to be charged"
        fi
    fi
    [ $flat = 1 ] && { show=$DIR/charge.png; secs=21600; }  # stays up after it dies
    [ -s "$show" ] && eips -f -g "$show"            # -f = full refresh, clears ghosting

    if [ "$chg" = 1 ]; then
        stay_awake $((REFRESH_MIN * 60))
        early=1                                     # if unplugged, stay awake a while
    else
        wifi_off
        if [ $early -gt 0 ]; then
            # Woken early again and again? Something is wrong, so slow down.
            if [ $early -gt 3 ]; then stay_awake 600; else stay_awake "$AWAKE"; fi
            [ "$(charging)" = "$chg" ] || continue  # plugged in while we waited
            reclaim; [ -s "$show" ] && eips -f -g "$show"
        fi
        sleep 3                                     # let the screen and Wi-Fi settle
        suspend "$secs"
    fi
done
