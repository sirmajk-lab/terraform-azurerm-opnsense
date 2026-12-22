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

# Azure guest agent (WALinuxAgent, package azure-agent from the OPNsense
# repository), for the VM status in the portal only. Extensions stay off:
# Azure ships them as Linux programs (Run Command, CustomScript, VMAccess),
# which would need the Linux ABI layer on the firewall. Provisioning stays
# with our first-boot hook; the agent does not touch the temporary disk,
# swap or SSH host keys, and is updated with OPNsense.
pkg install -y azure-agent
CONF=/usr/local/etc/waagent.conf
[ -f "$CONF" ] || cp "$CONF.sample" "$CONF"
setconf() {
  if grep -q "^$1=" "$CONF"; then
    sed -i '' "s|^$1=.*|$1=$2|" "$CONF"
  else
    echo "$1=$2" >> "$CONF"
  fi
}
setconf Provisioning.Agent disabled
setconf Provisioning.Enabled n
setconf Provisioning.RegenerateSshHostKeyPair n
setconf Provisioning.DeleteRootPassword n
setconf ResourceDisk.Format n
setconf ResourceDisk.EnableSwap n
setconf Extensions.Enabled n
setconf AutoUpdate.Enabled n
setconf AutoUpdate.UpdateToLatestVersion n
setconf OS.EnableFirewall n
setconf Logs.Verbose n
rm -rf /var/lib/waagent/* 2> /dev/null || true
echo "==> azure-agent $(pkg query %v azure-agent):"
grep -E '^(Provisioning|ResourceDisk|Extensions|AutoUpdate)' "$CONF"

# First-boot hook: report ready to Azure, config.xml from user data.
install -d /usr/local/etc/rc.syshook.d/start
install -m 755 "$F/azure-provision" /usr/local/etc/rc.syshook.d/start/10-azure-provision

# Generic config with a random root password nobody knows.
hash=$(php -r 'echo password_hash(bin2hex(random_bytes(24)), PASSWORD_BCRYPT);')
sed "s|@ROOT_HASH@|${hash}|" "$F/image-config.xml" > /conf/config.xml
chmod 600 /conf/config.xml
rm -rf /conf/backup/* 2> /dev/null || true

# Machine identity and build traces: every VM gets its own on first boot.
rm -f /etc/hostid /var/db/azure-provision.done /var/log/waagent.log
rm -f /conf/sshd/ssh_host_* /etc/ssh/ssh_host_* 2> /dev/null || true
rm -f /var/db/dhclient.leases.* 2> /dev/null || true
rm -rf /var/db/nuageinit* 2> /dev/null || true
rm -f /root/.history /root/.sh_history
find /var/log -type f \( -name '*.log' -o -name '*.clog' -o -name 'messages' \) -exec sh -c ': > "$1"' _ {} \;
find /var/log -type f \( -name '*.gz' -o -name '*.bz2' -o -name '*.xz' \) -delete

echo "==> image finalized"
