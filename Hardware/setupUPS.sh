#!/bin/bash
# NUT setup for the USB UPS that enumerates as:
#   0001:0000 "ATCL FOR UPS"  (2000VA, Megatec protocol, firmware V3.99)
#
# Uses nutdrv_qx with no subdriver override (auto-detect works on NUT 2.8.1).
# Sets up standalone mode: driver + upsd + upsmon on this machine, so the PC
# shuts down cleanly when the UPS reports low battery (status OB LB).
#
# Safe to re-run: the ups.conf entry is only added if missing, and the
# upsd.users / upsmon.conf blocks are replaced between marker lines.
#
# Run as a normal user; it sudos where needed.

set -e

UPS_NAME="myups"
MON_USER="upsmon"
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
if sudo grep -q "^\[$UPS_NAME\]" /etc/nut/ups.conf; then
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
$END
EOF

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
