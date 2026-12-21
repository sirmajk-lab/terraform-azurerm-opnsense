# Basic example: one OPNsense firewall in a new VNet with two LAN networks.
# Each LAN has a workload subnet whose traffic (internet and the other LAN)
# goes through the firewall.
#
#   internet ── WAN hn0 ─┬─ LAN1 hn1 (10.100.1.4) ── snet-workload1 10.100.11.0/24
#                        └─ LAN2 hn2 (10.100.2.4) ── snet-workload2 10.100.12.0/24

terraform {
  required_version = ">= 1.6"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0, < 5.0"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

variable "subscription_id" {
  type = string
}

variable "location" {
  type    = string
  default = "polandcentral"
}

variable "management_cidr" {
  description = "Your public IP in CIDR form, e.g. 203.0.113.10/32."
  type        = string
}

variable "admin_password" {
  description = "OPNsense root password (web GUI). Pass it with TF_VAR_admin_password."
  type        = string
  sensitive   = true
}

variable "source_image_id" {
  description = "OPNsense image: Compute Gallery image definition or version ID (see image/)."
  type        = string
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

resource "azurerm_resource_group" "this" {
  name     = "rg-opnsense-example"
  location = var.location
}

resource "azurerm_virtual_network" "this" {
  name                = "vnet-opnsense-example"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  address_space       = ["10.100.0.0/16"]
}

resource "azurerm_subnet" "wan" {
  name                 = "snet-wan"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = ["10.100.0.0/26"]
}

locals {
  # Firewall LAN NIC subnet, its fixed IP, and the workload subnet behind it.
  lans = {
    lan1 = { nic_prefix = "10.100.1.0/26", nic_ip = "10.100.1.4", workload_prefix = "10.100.11.0/24" }
    lan2 = { nic_prefix = "10.100.2.0/26", nic_ip = "10.100.2.4", workload_prefix = "10.100.12.0/24" }
  }
}

resource "azurerm_subnet" "lan" {
  for_each             = local.lans
  name                 = "snet-${each.key}"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value.nic_prefix]
}

resource "azurerm_subnet" "workload" {
  for_each             = local.lans
  name                 = "snet-workload-${each.key}"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value.workload_prefix]
}

module "opnsense" {
  source = "../.."

  name                = "fw-example"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  source_image_id     = var.source_image_id
  vm_size             = "Standard_B4as_v2" # max 3 NICs: WAN + 2 LANs (D4as_v5 allows only 2)
  wan_subnet_id       = azurerm_subnet.wan.id

  lan_interfaces = [
    { name = "lan1", subnet_id = azurerm_subnet.lan["lan1"].id, private_ip = local.lans.lan1.nic_ip, routes = [local.lans.lan1.workload_prefix] },
    { name = "lan2", subnet_id = azurerm_subnet.lan["lan2"].id, private_ip = local.lans.lan2.nic_ip, routes = [local.lans.lan2.workload_prefix] },
  ]

  admin_password       = var.admin_password
  admin_ssh_public_key = file(pathexpand(var.ssh_public_key_path))
  management_cidrs     = [var.management_cidr]
}

# Each workload subnet sends internet traffic and traffic to the other LAN's
# workloads through its own firewall LAN NIC, so OPNsense rules decide.
# (Without the second route Azure would deliver LAN1 <-> LAN2 directly.)
resource "azurerm_route_table" "workload" {
  for_each            = local.lans
  name                = "rt-workload-${each.key}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  route {
    name                   = "default-via-opnsense"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = module.opnsense.lan_private_ips[each.key]
  }

  dynamic "route" {
    for_each = { for k, v in local.lans : k => v if k != each.key }
    content {
      name                   = "${route.key}-via-opnsense"
      address_prefix         = route.value.workload_prefix
      next_hop_type          = "VirtualAppliance"
      next_hop_in_ip_address = module.opnsense.lan_private_ips[each.key]
    }
  }
}

resource "azurerm_subnet_route_table_association" "workload" {
  for_each       = local.lans
  subnet_id      = azurerm_subnet.workload[each.key].id
  route_table_id = azurerm_route_table.workload[each.key].id
}

output "firewall_public_ip" {
  value = module.opnsense.public_ip_address
}

output "firewall_gui" {
  value = "https://${module.opnsense.public_ip_address}/"
}

output "firewall_lans" {
  value = module.opnsense.lan_interfaces
}
