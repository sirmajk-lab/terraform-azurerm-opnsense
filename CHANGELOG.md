# Changelog

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/) and the
project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Module skeleton: WAN/LAN NICs with IP forwarding, public IP, WAN NSG,
  FreeBSD marketplace VM, CustomScript bootstrap to OPNsense.
- `examples/basic`: firewall in a new VNet with two LANs, each with a
  workload subnet routed through the firewall.

- `opnsense_upgrade_to` (default `latest`): one-time boot hook that applies
  minor updates and major upgrades after the bootstrap, so the firewall ends
  on the newest release (26.7 on FreeBSD 15) although Azure Marketplace only
  has FreeBSD 14.
- Azure guest agent: package `azure-agent` from the OPNsense repository,
  installed after the bootstrap and kept running by a boot hook
  (provisioning off, temporary disk untouched).
- Guard in `bootstrap.sh`: when the returning agent replays the extension on
  a running OPNsense, the bootstrap is skipped.

### Changed

- Defaults: FreeBSD image 14.5, base release `opnsense_release = "26.1"`
  (the newest release built on FreeBSD 14).
- The optional `config_xml` is written to `/conf/config.xml`, which
  `opnsense-bootstrap` keeps (it wipes `/conf` only for a factory reset).

- **Breaking:** `lan_subnet_id` / `lan_private_ip` replaced by
  `lan_interfaces` (list, 1 to 7 LANs: `hn1`, `hn2`...), and output
  `lan_private_ip` by `lan_private_ips` (map) and `lan_interfaces`.
