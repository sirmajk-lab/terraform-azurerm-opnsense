#!/bin/sh
# Stage 1 (FreeBSD, root): install OPNsense with opnsense-bootstrap.
# Then reboot into OPNsense; Packer then reconnects as root with
# the same build key, which build-config.xml gives to the OPNsense root user.
set -eu

: "${OPNSENSE_SERIES:?OPNSENSE_SERIES not set}"
BOOTSTRAP_URL="https://raw.githubusercontent.com/opnsense/update/master/src/bootstrap/opnsense-bootstrap.sh.in"

echo "==> FreeBSD $(freebsd-version), installing OPNsense ${OPNSENSE_SERIES}"

# OPNsense keeps /conf/config.xml through the bootstrap (wiped only with -f).
keys_b64=$(b64encode -r - < /root/.ssh/authorized_keys | tr -d '\n')
mkdir -p /conf
sed "s|@ROOT_KEYS_B64@|${keys_b64}|" /tmp/build-config.xml > /conf/config.xml
chmod 600 /conf/config.xml

fetch -o /tmp/opnsense-bootstrap.sh "$BOOTSTRAP_URL"

# -y: no questions. Newer versions end with "Please reboot." instead of
# rebooting, so reboot here (detached, so this script exits cleanly).
sh /tmp/opnsense-bootstrap.sh -r "$OPNSENSE_SERIES" -y
echo "==> bootstrap done, rebooting into OPNsense"
(sleep 2 && /sbin/shutdown -r now) > /dev/null 2>&1 &
