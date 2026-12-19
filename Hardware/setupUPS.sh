#!/bin/bash
# NUT setup for the USB UPS that enumerates as:
#   0001:0000 "ATCL FOR UPS"  (2000VA, Megatec protocol, firmware V3.99)
#
# Uses nutdrv_qx with no subdriver override (auto-detect works on NUT 2.8.1).
# Sets up standalone mode: driver + upsd + upsmon on this machine, so the PC
# shuts down cleanly after 5 minutes on battery (upssched timer), or earlier
# if the UPS reports low battery (status OB LB). upsNotify.sh shows a desktop
# notification every minute while on battery.
#
# Safe to re-run: the ups.conf entry is only added if missing, and the
# upsd.users / upsmon.conf blocks are replaced between marker lines.
#
# Run as a normal user; it sudos where needed.

set -e

UPS_NAME="myups"
MON_USER="upsmon"
SHUTDOWN_AFTER=300   # seconds on battery before shutdown; keep in sync with upsNotify.sh
BEGIN="# BEGIN setupUPS.sh"
END="# END setupUPS.sh"

echo "=============================================="
echo " NUT UPS setup ($UPS_NAME)"
echo "=============================================="

#==============================================
# Dependencies
#==============================================
sudo apt-get update
sudo apt-get install -y nut nut-client nut-server

#==============================================
# nut.conf: standalone
#==============================================
sudo sed -i 's/^MODE=.*/MODE=standalone/' /etc/nut/nut.conf

#==============================================
# ups.conf: driver entry
#==============================================
if sudo grep -q "^[[:space:]]*\[$UPS_NAME\]" /etc/nut/ups.conf; then
  echo "ups.conf already has [$UPS_NAME], leaving it alone."
else
  sudo tee -a /etc/nut/ups.conf >/dev/null <<EOF

[$UPS_NAME]
    driver = nutdrv_qx
    port = auto
    vendorid = 0001
    productid = 0000
    desc = "ATCL USB UPS"
EOF
fi

#==============================================
# udev: let the nut user open the USB device
#==============================================
echo 'SUBSYSTEM=="usb", ATTR{idVendor}=="0001", ATTR{idProduct}=="0000", MODE="0664", GROUP="nut"' |
  sudo tee /etc/udev/rules.d/90-ups-atcl.rules >/dev/null
sudo udevadm control --reload-rules
sudo udevadm trigger

#==============================================
# upsd.users + upsmon.conf: monitor account
#==============================================
PASS=$(head -c 18 /dev/urandom | base64 | tr -d '/+=')

sudo sed -i "/^$BEGIN/,/^$END/d" /etc/nut/upsd.users /etc/nut/upsmon.conf

sudo tee -a /etc/nut/upsd.users >/dev/null <<EOF
$BEGIN
[$MON_USER]
    password = $PASS
    upsmon primary
$END
EOF

sudo tee -a /etc/nut/upsmon.conf >/dev/null <<EOF
$BEGIN
MONITOR $UPS_NAME@localhost 1 $MON_USER $PASS primary
NOTIFYCMD /sbin/upssched
NOTIFYFLAG ONBATT SYSLOG+WALL+EXEC
NOTIFYFLAG ONLINE SYSLOG+WALL+EXEC
$END
EOF

#==============================================
# upssched: shut down after SHUTDOWN_AFTER seconds on battery
#==============================================
# The stock upssched.conf has only comments plus a CMDSCRIPT line, so it is
# replaced whole (original kept once as upssched.conf.orig).
[ -e /etc/nut/upssched.conf.orig ] || sudo cp -p /etc/nut/upssched.conf /etc/nut/upssched.conf.orig

sudo tee /etc/nut/upssched.conf >/dev/null <<EOF
# Written by setupUPS.sh
CMDSCRIPT /etc/nut/upssched-cmd
PIPEFN /run/nut/upssched.pipe
LOCKFN /run/nut/upssched.lock

AT ONBATT * START-TIMER onbatt-shutdown $SHUTDOWN_AFTER
AT ONLINE * CANCEL-TIMER onbatt-shutdown
EOF

sudo tee /etc/nut/upssched-cmd >/dev/null <<'EOF'
#!/bin/sh
# Written by setupUPS.sh. Called by upssched (as user nut) when a timer fires.
case "$1" in
  onbatt-shutdown)
    logger -t upssched-cmd "On battery too long, forcing shutdown"
    /sbin/upsmon -c fsd
    ;;
esac
EOF
sudo chown root:nut /etc/nut/upssched.conf /etc/nut/upssched-cmd
sudo chmod 640 /etc/nut/upssched.conf
sudo chmod 750 /etc/nut/upssched-cmd

#==============================================
# Desktop warnings (notify-send) via user autostart
#==============================================
NOTIFY_SCRIPT="$(dirname "$(readlink -f "$0")")/upsNotify.sh"
mkdir -p "$HOME/.config/autostart"
cat > "$HOME/.config/autostart/upsNotify.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=UPS notifications
Exec=$NOTIFY_SCRIPT
X-LXQt-Need-Tray=false
EOF
pgrep -f "$NOTIFY_SCRIPT" >/dev/null || setsid "$NOTIFY_SCRIPT" >/dev/null 2>&1 &

#==============================================
# Services
#==============================================
sudo systemctl enable nut-server nut-monitor
sudo systemctl restart nut-driver-enumerator nut-server nut-monitor

#==============================================
# Check
#==============================================
sleep 3
echo
echo "UPS status: $(upsc "$UPS_NAME" ups.status 2>/dev/null)   (OL = mains, OB = battery, LB = low)"
echo "Battery:    $(upsc "$UPS_NAME" battery.charge 2>/dev/null)%"
echo
systemctl --no-pager --lines=5 status nut-monitor || true
