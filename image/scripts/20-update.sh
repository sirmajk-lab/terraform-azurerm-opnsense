#!/bin/sh
# Stage 2 (OPNsense, root): bring the series to its newest minor release.
# opnsense-update updates packages, base and kernel; the reboot that follows
# loads the new kernel before the image is finalized.
set -eu

echo "==> installed: $(opnsense-version)"
opnsense-update -bkp
echo "==> after update: $(opnsense-version), rebooting"
(sleep 2 && /sbin/shutdown -r now) > /dev/null 2>&1 &
