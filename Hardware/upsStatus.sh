#!/bin/bash
# One-line UPS status for the LXQt "Custom Command" panel widget.
# Needs NUT set up by setupUPS.sh (UPS name: myups).
s=$(upsc myups ups.status 2>/dev/null)
c=$(upsc myups battery.charge 2>/dev/null)
case $s in
  *OB*) i="🔋" ;;
  *OL*) i="🔌" ;;
  *)    i="UPS?" ;;
esac
echo "$i ${c}%"
