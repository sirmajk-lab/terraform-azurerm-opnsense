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
| VM from the OPNsense image | Ready OPNsense (newest release), configured on the first boot from `user_data` |

All NICs have IP forwarding enabled. Boot diagnostics are on, so the
**serial console** in the Azure portal works if you lock yourself out.

## Usage

```hcl
module "opnsense" {
  source = "github.com/sirmajk-lab/terraform-azurerm-opnsense?ref=v0.1.0"

  name                = "fw1"
  resource_group_name = "rg-hub"
  location            = "polandcentral"
  vm_size             = "Standard_B4as_v2" # 3 NICs
  source_image_id     = "/communityGalleries/majkdevops-e17b3876-3281-4023-bed6-da3fd18643e9/images/opnsense/versions/latest"
  wan_subnet_id       = azurerm_subnet.wan.id

  lan_interfaces = [
    { name = "lan1", subnet_id = azurerm_subnet.lan1.id, private_ip = "10.0.1.4" }, # hn1
    { name = "lan2", subnet_id = azurerm_subnet.lan2.id, private_ip = "10.0.2.4" }, # hn2
  ]

  admin_password       = var.opnsense_root_password # web GUI and console
  admin_ssh_public_key = file("~/.ssh/id_ed25519.pub") # SSH as root
  management_cidrs     = ["203.0.113.10/32"]
}
```

Then point the route tables of the protected subnets at
`module.opnsense.lan_private_ips["lan1"]` (or `"lan2"`). Add a route for the
other LAN's prefix too, otherwise Azure delivers LAN-to-LAN traffic directly
and bypasses the firewall. See [examples/basic](examples/basic).

### The OPNsense image

**Public image, ready to use** (Azure Community Gallery, regions
`swedencentral` and `polandcentral`):

```
/communityGalleries/majkdevops-e17b3876-3281-4023-bed6-da3fd18643e9/images/opnsense/versions/latest
```

Use `versions/latest` or a fixed version such as `versions/26.7.1103`. The ID
is case-sensitive for the azurerm provider. List the versions with:

```sh
az sig image-version list-community -l swedencentral -i opnsense \
  --public-gallery-name majkdevops-e17b3876-3281-4023-bed6-da3fd18643e9 -o table
```

You can also build the image in your own subscription, see below.

The module starts the VM from a ready OPNsense image in an Azure Compute
Gallery. [image/](image) builds it, without Azure Marketplace:

1. The official **FreeBSD VM image** (`BASIC-CLOUDINIT`, from
   download.freebsd.org, checksum verified) starts in QEMU.
2. `opnsense-bootstrap` installs the **newest OPNsense** series directly
   (26.7 on FreeBSD 15), then the newest minor release.
3. A first-boot hook provisions the VM instead of the Azure agent. On every
   boot it reports the VM ready to Azure; on the first boot it grows the file
   system to the OS disk, installs `config.xml` from the VM's `user_data` and
   reboots into it.
4. The Azure guest agent (`azure-agent` from the OPNsense repository) only
   reports the VM status to the portal. **VM extensions are off** (Run
   Command, CustomScript, VMAccess, Azure Monitor Agent): Azure ships them as
   Linux programs, and running them would need the Linux ABI layer on the
   firewall. Use SSH, the serial console or the OPNsense API instead.
5. The disk becomes a VHD and a new image version in the gallery.

GitHub Actions ([image.yml](.github/workflows/image.yml)) runs this every week
and publishes a version only when OPNsense has a new release, e.g. OPNsense
26.7.11p3 as gallery version `26.7.1103`. See [image/README.md](image/README.md)
to build it in your own subscription.

With `source_image_id` set to the image definition, `terraform apply` takes
about **4 minutes** and the firewall runs its final configuration. Existing
firewalls are not replaced by newer images: update them in OPNsense (GUI or
console option 12).

`config.xml` travels in `user_data`, which anyone with read access to the VM
in Azure can read. It holds the root password only as a bcrypt hash, the SSH
public key and the network settings.

Without `user_data` (a VM made from the image by hand) the firewall stays
closed: no SSH, no web GUI access, no inbound rules and a random root
password.

### VM size and number of LANs

Every LAN is one more NIC, and each VM size has a NIC limit. Check it before
adding LANs:

```sh
az vm list-skus -l <region> --size <size> \
  --query "[].capabilities[?name=='MaxNetworkInterfaces'].value" -o tsv
```

The image is **Hyper-V generation 2** and uses the `hn` (netvsc) network
driver. Sizes with MANA network adapters and NVMe disks only (most v6 and v7
sizes) do not work with it yet. Tested: `Standard_D2ds_v4` (2 vCPU, 3 NICs).
Other sizes with 3 NICs: `Standard_B2s` and `Standard_B2ms` (2 vCPU),
`Standard_B4as_v2` (4 vCPU).

## Inputs

| Name | Description | Default |
|---|---|---|
| `name` | Base name of the VM and its resources | required |
| `resource_group_name` | Existing resource group | required |
| `location` | Azure region | required |
| `wan_subnet_id` | Subnet for WAN (`hn0`) | required |
| `lan_interfaces` | List of LANs `{ name, subnet_id, private_ip, routes }`; order gives `hn1`, `hn2`... | required |
| `source_image_id` | OPNsense image: gallery image definition (newest version) or version ID | required |
| `admin_password` | OPNsense root password (GUI, console), at least 12 characters | required |
| `admin_ssh_public_key` | SSH public key of the OPNsense root account | required |
| `management_cidrs` | Sources allowed to SSH/GUI on WAN | required |
| `wan_private_ip` | Static private IP of WAN | `null` (dynamic) |
| `vm_size` | VM size | `Standard_B2as_v2` |
| `wan_inbound_ports` | Ports opened from the internet for port forwarding | `[]` |
| `hostname` / `domain` | OPNsense host name and domain | `name` / `internal` |
| `config_xml` | Own initial `config.xml` instead of the generated one | `null` |
| `admin_username` | User name Azure requires; OPNsense ignores it | `azureuser` |
| `os_disk_type` / `os_disk_size_gb` | OS disk | `StandardSSD_LRS` / `32` |
| `accelerated_networking` | Accelerated networking on all NICs | `false` |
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

- [x] Prebuilt OPNsense image (newest release) from the official FreeBSD image, built weekly by GitHub Actions, published to an Azure Compute Gallery
- [x] v0.1: single firewall from the image, generated `config.xml` with several LANs, Azure agent for status
- [x] Public image (Azure Community Gallery), so no own build is needed
- [ ] v0.3: hub-and-spoke example with VNet peering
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
