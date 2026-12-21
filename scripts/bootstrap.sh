#!/bin/sh
# Turns a FreeBSD Azure VM into OPNsense.
# Run once by the CustomScript extension:  sh bootstrap.sh <release> [config.xml base64]
#
# Status: draft (v0.x). Steps marked TODO are verified in the first test deploy.
set -eu

RELEASE="${1:?usage: bootstrap.sh <opnsense-release> [config-base64]}"
CONFIG_B64="${2:-}"
LOG=/var/log/opnsense-bootstrap.log
BOOTSTRAP_URL="https://raw.githubusercontent.com/opnsense/update/master/src/bootstrap/opnsense-bootstrap.sh.in"

echo "$(date) start, release ${RELEASE}" >> "$LOG"

fetch -o /tmp/opnsense-bootstrap.sh "$BOOTSTRAP_URL" >> "$LOG" 2>&1

# Optional ready-made config: hn0 = WAN, hn1 = LAN, hn2... = OPT1..., all DHCP (Azure assigns
# the IPs on the NICs), "block private networks" off on WAN (the WAN IP is
# private, Azure NATs the public IP), SSH and serial console enabled.
# TODO: check that opnsense-bootstrap keeps /usr/local/etc/config.xml.
if [ -n "$CONFIG_B64" ]; then
  mkdir -p /usr/local/etc
  echo "$CONFIG_B64" | b64decode -r > /usr/local/etc/config.xml
  echo "$(date) config.xml written" >> "$LOG"
fi

# TODO: keep or reinstall the Azure guest agent after the switch to OPNsense
# packages, so the portal shows the VM as ready.

# opnsense-bootstrap reboots at the end. Run it detached so the extension can
# report success before the reboot.
nohup sh /tmp/opnsense-bootstrap.sh -r "$RELEASE" -y >> "$LOG" 2>&1 &

echo "$(date) opnsense-bootstrap started in background" >> "$LOG"
