#!/bin/sh
# Turns a FreeBSD Azure VM into OPNsense and brings it to the newest release.
# Run once by the CustomScript extension:
#   sh bootstrap.sh <base-release> <upgrade-to> [config.xml base64]
#
#   base-release  OPNsense release that opnsense-bootstrap installs. Its FreeBSD
#                 major version must match the image (26.1 = FreeBSD 14).
#   upgrade-to    "latest": keep doing major upgrades while one is offered,
#                 "none":   stay on base-release (minor updates only),
#                 "26.7":   major upgrades up to and including this release.
#
# Why two steps: the newest OPNsense (26.7) is built on FreeBSD 15, Azure
# Marketplace has FreeBSD up to 14.x, and opnsense-bootstrap needs the same
# FreeBSD major version. The major upgrade done afterwards is the regular
# OPNsense upgrade path (same as console option 12 or the GUI).
#
# Status: draft (v0.x). Steps marked TODO are verified in the first test deploy.
set -eu

RELEASE="${1:?usage: bootstrap.sh <base-release> <upgrade-to> [config-base64]}"
UPGRADE_TO="${2:?usage: bootstrap.sh <base-release> <upgrade-to> [config-base64]}"
CONFIG_B64="${3:-}"
LOG=/var/log/opnsense-bootstrap.log
BOOTSTRAP_URL="https://raw.githubusercontent.com/opnsense/update/master/src/bootstrap/opnsense-bootstrap.sh.in"
HOOK=/usr/local/etc/rc.syshook.d/start/99-azure-firmware

echo "$(date) start, base ${RELEASE}, upgrade to ${UPGRADE_TO}" >> "$LOG"

fetch -o /tmp/opnsense-bootstrap.sh "$BOOTSTRAP_URL" >> "$LOG" 2>&1

# Optional ready-made config: hn0 = WAN, hn1 = LAN, hn2... = OPT1..., all DHCP
# (Azure assigns the IPs on the NICs), "block private networks" off on WAN
# (the WAN IP is private, Azure NATs the public IP), SSH and serial console on.
# /conf survives opnsense-bootstrap (it is wiped only with -f, factory reset).
if [ -n "$CONFIG_B64" ]; then
  mkdir -p /conf
  echo "$CONFIG_B64" | b64decode -r > /conf/config.xml
  chmod 600 /conf/config.xml
  echo "$(date) /conf/config.xml written" >> "$LOG"
fi

# Boot hook: after every boot, apply minor updates and then major upgrades
# until upgrade-to is reached, then remove itself. Each step may reboot.
# The file is not owned by any package, so "pkg delete -fa" in the bootstrap
# leaves it in place.
mkdir -p "$(dirname "$HOOK")"
cat > "$HOOK" <<EOF
#!/bin/sh
# Installed by terraform-azurerm-opnsense. Removes itself when done.
UPGRADE_TO="${UPGRADE_TO}"
EOF
cat >> "$HOOK" <<'EOF'
SELF=/usr/local/etc/rc.syshook.d/start/99-azure-firmware
LOG=/var/log/opnsense-bootstrap.log
RUNS=/var/db/azure-firmware.runs
MAX_RUNS=8

# true if major release $1 may be installed
allowed() {
  case "$UPGRADE_TO" in
  latest) return 0 ;;
  none)   return 1 ;;
  *) [ "$(printf '%s\n%s\n' "$1" "$UPGRADE_TO" | sort -V | head -n 1)" = "$1" ] ;;
  esac
}

major_upgrade() {
  NEXT=$(opnsense-update -vR)
  if [ -n "$NEXT" ] && allowed "$NEXT"; then
    echo "$(date) major upgrade to $NEXT"
    /usr/local/etc/rc.firmware upgrade "$NEXT" # reboots when done
    exit 0
  fi
}

work() {
  sleep 60 # let the network and pkg mirrors settle after boot
  N=$(( $(cat "$RUNS" 2>/dev/null || echo 0) + 1 ))
  echo "$N" > "$RUNS"
  echo "$(date) firmware run $N, installed $(opnsense-version -v)"
  if [ "$N" -gt "$MAX_RUNS" ]; then
    echo "$(date) giving up after $MAX_RUNS runs, update manually (console option 12)"
    rm -f "$SELF" "$RUNS"
    exit 1
  fi

  major_upgrade
  /usr/local/etc/rc.firmware # minor updates, reboots if base or kernel changed
  major_upgrade              # the last minor release may unlock the next major

  echo "$(date) done, installed $(opnsense-version -v)"
  rm -f "$SELF" "$RUNS"
}

# Do not hold up the boot.
work >> "$LOG" 2>&1 &
EOF
chmod 755 "$HOOK"
echo "$(date) boot hook installed: $HOOK" >> "$LOG"

# TODO: keep or reinstall the Azure guest agent after the switch to OPNsense
# packages, so the portal shows the VM as ready.

# opnsense-bootstrap reboots at the end. Run it detached so the extension can
# report success before the reboot.
nohup sh /tmp/opnsense-bootstrap.sh -r "$RELEASE" -y >> "$LOG" 2>&1 &

echo "$(date) opnsense-bootstrap started in background" >> "$LOG"
