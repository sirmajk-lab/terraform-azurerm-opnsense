# terraform-azurerm-opnsense

Terraform module that deploys an **OPNsense® firewall on Microsoft Azure**: a
low-cost network virtual appliance (NVA) for egress NAT, port forwarding,
IPsec site-to-site VPN and traffic filtering between VNets.

> **Status: early development (v0.x).** Not ready for production yet.
> Interfaces may change until v1.0.0.

## Why

Azure Firewall starts at roughly 290 USD/month (Basic) and 900 USD/month
(Standard). For a small hub-and-spoke network, OPNsense on a 2 vCPU VM costs
the price of the VM, with a web GUI, IPsec, NAT, FQDN aliases and IDS/IPS.

## What it creates

| Resource | Purpose |
|---|---|
| Public IP (Standard, static) | WAN address, egress IP of the protected subnets |
| NIC `hn0` WAN + NSG | Internet side; management (22/443) only from `management_cidrs` |
| NIC per LAN: `hn1`, `hn2`... | Trusted networks (`lan_interfaces`, 1 to 7); each is the next hop for route tables of its subnets |
| Linux VM (FreeBSD marketplace image) | Converted to OPNsense on first boot |
| CustomScript extension | Runs `opnsense-bootstrap` once, then upgrades to the newest release |
| Marketplace agreement (optional) | Accepts the FreeBSD image terms |

Both NICs have IP forwarding enabled. Boot diagnostics are on, so the
**serial console** in the Azure portal works if you lock yourself out.

## Usage

```hcl
module "opnsense" {
  source = "github.com/sirmajk-lab/terraform-azurerm-opnsense?ref=v0.1.0"

  name                = "fw1"
  resource_group_name = "rg-hub"
  location            = "polandcentral"
  vm_size             = "Standard_B4as_v2" # 3 NICs
  wan_subnet_id       = azurerm_subnet.wan.id

  lan_interfaces = [
    { name = "lan1", subnet_id = azurerm_subnet.lan1.id, private_ip = "10.0.1.4" }, # hn1
    { name = "lan2", subnet_id = azurerm_subnet.lan2.id, private_ip = "10.0.2.4" }, # hn2
  ]

  admin_ssh_public_key = file("~/.ssh/id_ed25519.pub")
  management_cidrs     = ["203.0.113.10/32"]
}
```

Then point the route tables of the protected subnets at
`module.opnsense.lan_private_ips["lan1"]` (or `"lan2"`). Add a route for the
other LAN's prefix too, otherwise Azure delivers LAN-to-LAN traffic directly
and bypasses the firewall. See [examples/basic](examples/basic).

### How OPNsense gets installed

Azure Marketplace has FreeBSD images up to 14.x, while the newest OPNsense
(26.7) runs on FreeBSD 15, and `opnsense-bootstrap` needs the same FreeBSD
major version. So the module works in two steps:

1. `opnsense-bootstrap` turns FreeBSD 14.5 into OPNsense **26.1** and reboots.
2. A one-time boot hook applies minor updates and then the **major upgrade to
   26.7** (the regular OPNsense upgrade path, as in the GUI or console option
   12), and removes itself. With `opnsense_upgrade_to = "latest"` it keeps
   going while a newer major release is offered.

The **Azure guest agent** (`azure-agent`, Microsoft WALinuxAgent, packaged by
OPNsense in its own repository) is installed right after the bootstrap and is
updated with the other OPNsense packages. The portal shows the VM as *Ready*
and extensions such as Run Command work. Provisioning by the agent is off (the
VM is already provisioned) and it does not touch the temporary disk.

Each step reboots the VM: allow about **30-40 minutes** after `terraform apply`
before the firewall is final. Management is reachable only from
`management_cidrs` during that time. Progress is logged to
`/var/log/opnsense-bootstrap.log`.

A prebuilt image (OPNsense 26.7 from the first boot, built by GitHub Actions)
is planned, see the roadmap.

### VM size and number of LANs

Every LAN is one more NIC, and each VM size has a NIC limit. Check it before
adding LANs:

```sh
az vm list-skus -l <region> --size <size> \
  --query "[].capabilities[?name=='MaxNetworkInterfaces'].value" -o tsv
```

The FreeBSD image is a marketplace image: accept its terms once per
subscription, either with `accept_marketplace_terms = true` or with:

```sh
az vm image terms accept --publisher thefreebsdfoundation \
  --offer freebsd-14_5 --plan 14_5-release-amd64-gen2-ufs
```

## Inputs

| Name | Description | Default |
|---|---|---|
| `name` | Base name of the VM and its resources | required |
| `resource_group_name` | Existing resource group | required |
| `location` | Azure region | required |
| `wan_subnet_id` | Subnet for WAN (`hn0`) | required |
| `lan_interfaces` | List of LANs `{ name, subnet_id, private_ip }`; order gives `hn1`, `hn2`... | required |
| `admin_ssh_public_key` | SSH public key for the initial user | required |
| `management_cidrs` | Sources allowed to SSH/GUI on WAN | required |
| `wan_private_ip` | Static private IP of WAN | `null` (dynamic) |
| `vm_size` | VM size | `Standard_B2as_v2` |
| `wan_inbound_ports` | Ports opened from the internet for port forwarding | `[]` |
| `opnsense_release` | Base release installed by `opnsense-bootstrap` (must match FreeBSD major) | `26.1` |
| `opnsense_upgrade_to` | `latest`, a major release like `26.7`, or `none` | `latest` |
| `freebsd_image` | FreeBSD marketplace offer/SKU | FreeBSD 14.5 gen2 UFS |
| `accept_marketplace_terms` | Accept image terms in the subscription | `false` |
| `config_xml` | Initial OPNsense `config.xml` | `null` |
| `os_disk_type` / `os_disk_size_gb` | OS disk | `StandardSSD_LRS` / `32` |
| `accelerated_networking` | Accelerated networking on both NICs | `false` |
| `tags` | Tags for all resources | `{}` |

## Outputs

| Name | Description |
|---|---|
| `public_ip_address` | WAN public IP |
| `wan_private_ip` | WAN NIC private IP |
| `lan_private_ips` | Map LAN name → private IP, the next hop for route tables |
| `lan_interfaces` | Map LAN name → `{ device, private_ip, nic_id }` |
| `vm_id`, `vm_name` | The VM |

## Roadmap

- [ ] v0.1: single firewall, verified bootstrap, automatic upgrade to the newest release, Azure guest agent, default `config.xml`
- [ ] v0.3: hub-and-spoke example with VNet peering
- [ ] v0.4: prebuilt OPNsense image (newest release) built by GitHub Actions and published to an Azure Compute Gallery; module input to use it instead of the bootstrap
- [ ] v1.0: high availability (two VMs behind an internal load balancer)

## Support

- Bugs and feature requests: [Issues](../../issues)
- Questions: [Discussions](../../discussions)
- Security problems: privately, see [SECURITY.md](SECURITY.md)
- Paid deployment, maintenance or review of your Azure network:
  **Majk DevOps**, jbrodziak@icloud.com, see [SUPPORT.md](SUPPORT.md)

## Trademarks

OPNsense® is a registered trademark of Deciso B.V. FreeBSD® is a registered
trademark of The FreeBSD Foundation. This project is independent and is not
affiliated with or endorsed by either of them.

## License

[Apache License 2.0](LICENSE). Maintained by **Majk DevOps**.
