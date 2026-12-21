#!/bin/sh
# Stage 3 (OPNsense, root): turn the build VM into a generic Azure image.
# The build key and /tmp are removed last, by files/shutdown.sh (Packer's
# shutdown command), because Packer needs one more SSH login for it.
set -eu

F=/tmp/image-files

echo "==> OPNsense $(opnsense-version -v) on $(uname -r)"
echo "==> Hyper-V support in the kernel:"
sysctl -n kern.conftxt | grep -Ei 'hyperv|hv_|netvsc|storvsc' || echo "    (no hyperv lines in kern.conftxt, check the drivers)"
[ -x /etc/rc.d/growfs ] && echo "==> growfs available" || echo "==> WARNING: /etc/rc.d/growfs missing, first boot will not grow the disk"

# First-boot hook: report ready to Azure, config.xml from user data.
install -d /usr/local/etc/rc.syshook.d/start
install -m 755 "$F/azure-provision" /usr/local/etc/rc.syshook.d/start/10-azure-provision

# Generic config with a random root password nobody knows.
hash=$(php -r 'echo password_hash(bin2hex(random_bytes(24)), PASSWORD_BCRYPT);')
sed "s|@ROOT_HASH@|${hash}|" "$F/image-config.xml" > /conf/config.xml
chmod 600 /conf/config.xml
rm -rf /conf/backup/* 2> /dev/null || true

# Machine identity and build traces: every VM gets its own on first boot.
rm -f /etc/hostid /var/db/azure-provision.done
rm -f /conf/sshd/ssh_host_* /etc/ssh/ssh_host_* 2> /dev/null || true
rm -f /var/db/dhclient.leases.* 2> /dev/null || true
rm -rf /var/db/nuageinit* 2> /dev/null || true
rm -f /root/.history /root/.sh_history
find /var/log -type f \( -name '*.log' -o -name '*.clog' -o -name 'messages' \) -exec sh -c ': > "$1"' _ {} \;
find /var/log -type f \( -name '*.gz' -o -name '*.bz2' -o -name '*.xz' \) -delete

echo "==> image finalized"
