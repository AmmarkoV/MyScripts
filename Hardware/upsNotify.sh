#!/bin/bash
# Desktop warnings while the UPS is on battery: one notify-send per minute
# with a countdown, and one when mains power returns.
# Runs in the user's session (started by ~/.config/autostart/upsNotify.desktop,
# which setupUPS.sh creates). The shutdown itself is done by NUT's upssched,
# not by this script; SHUTDOWN_AFTER only drives the countdown text and must
# match the START-TIMER value in /etc/nut/upssched.conf. Because the UPS is
# checked once a minute, the first warning can lag the outage by up to 60 s.

SHUTDOWN_AFTER=300

ob_since=""
while true; do
  s=$(upsc myups ups.status 2>/dev/null)
  now=$(date +%s)
  if [[ $s == *OB* ]]; then
    [ -z "$ob_since" ] && ob_since=$now
    left=$(( (SHUTDOWN_AFTER - (now - ob_since) + 59) / 60 ))
    c=$(upsc myups battery.charge 2>/dev/null)
    notify-send -u critical -i battery-caution "Power lost: on UPS battery (${c}%)" \
      "The PC will shut down in about ${left} min unless power returns."
  elif [ -n "$ob_since" ] && [[ $s == *OL* ]]; then
    ob_since=""
    notify-send -i battery-full-charging "Power restored" "Shutdown cancelled."
  fi
  sleep 60
done
