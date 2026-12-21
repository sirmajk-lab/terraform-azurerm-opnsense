#!/bin/sh
# Packer's shutdown command: remove the build key and leftovers, power off.
# The SSH session running this survives the removal of the key.
rm -rf /root/.ssh
rm -rf /tmp/image-files /tmp/build-config.xml /tmp/opnsense-bootstrap.sh /tmp/script_*.sh
/sbin/shutdown -p now
