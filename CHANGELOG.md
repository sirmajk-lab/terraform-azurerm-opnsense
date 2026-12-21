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

### Changed

- **Breaking:** `lan_subnet_id` / `lan_private_ip` replaced by
  `lan_interfaces` (list, 1 to 7 LANs: `hn1`, `hn2`...), and output
  `lan_private_ip` by `lan_private_ips` (map) and `lan_interfaces`.
