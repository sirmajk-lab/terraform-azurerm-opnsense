# Changelog

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/) and the
project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.1] - 2026-12-22

### Fixed

- Generated firewall rules and outbound NAT are now written to the current
  OPNsense model (`OPNsense/Firewall/Filter`: `rules`, `snatrules`) instead
  of the legacy `<filter>` and `<nat><outbound>` sections. OPNsense 26 shows
  legacy rules read-only in Firewall > Rules; the new ones can be selected,
  edited and deleted. Existing firewalls keep their rules (config.xml is
  read on the first boot only).

### Added

- Public image in the Azure Community Gallery
  (`/communityGalleries/majkdevops-e17b3876-3281-4023-bed6-da3fd18643e9/images/opnsense`),
  regions swedencentral, polandcentral and spaincentral; the weekly build
  publishes there and keeps the newest 2 versions.

## [0.1.0] - 2026-12-22

### Added

- `image/`: builds the OPNsense image from the official FreeBSD VM image
  (download.freebsd.org, `BASIC-CLOUDINIT`), with Packer and QEMU:
  `opnsense-bootstrap` installs the newest OPNsense series directly
  (26.7 on FreeBSD 15). `publish.sh` uploads it to an Azure Compute Gallery.
- First-boot hook in the image instead of the Azure agent: reports the VM
  ready, grows the file system, installs `config.xml` from `user_data`.
- GitHub Actions workflow `image.yml`: weekly build, publishes new OPNsense
  releases only (OIDC login to Azure, no secrets).
- Azure guest agent in the image, for the VM status in the portal only.
  VM extensions are disabled: they are Linux programs (tested: Run Command
  fails with "Exec format error"), and enabling the Linux ABI layer on a
  firewall would weaken it.
- `source_image_id` (required): the VM starts from that image.
- Generated `config.xml`: `hn0` WAN (DHCP), `hn1`.. LANs with static IPs,
  routes and gateways for the networks behind each LAN, outbound NAT,
  management rules from `management_cidrs`, root password and SSH key, the
  public IP as an allowed GUI host name (OPNsense checks HTTP_REFERER and
  sees only the private WAN IP).
- `examples/basic`: firewall in a new VNet with two LANs, each with a
  workload subnet routed through the firewall.

### Removed

- **Breaking:** the FreeBSD marketplace image and the CustomScript bootstrap
  (`opnsense_release`, `opnsense_upgrade_to`, `freebsd_image`,
  `accept_marketplace_terms`, `scripts/bootstrap.sh`). The CustomScript
  extension does not run on FreeBSD 14.5 (Python 3.12), and the bootstrap
  needed 30-40 minutes of upgrades after every deployment.

### Changed

- **Breaking:** `lan_subnet_id` / `lan_private_ip` replaced by
  `lan_interfaces` (list, 1 to 7 LANs: `hn1`, `hn2`...), and output
  `lan_private_ip` by `lan_private_ips` (map) and `lan_interfaces`.

[Unreleased]: https://github.com/sirmajk-lab/terraform-azurerm-opnsense/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/sirmajk-lab/terraform-azurerm-opnsense/releases/tag/v0.1.0
