# Basic example: one OPNsense firewall in a new VNet, with a workload subnet
# whose internet traffic goes through the firewall.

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

resource "azurerm_subnet" "lan" {
  name                 = "snet-lan"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = ["10.100.1.0/26"]
}

resource "azurerm_subnet" "workload" {
  name                 = "snet-workload"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = ["10.100.2.0/24"]
}

module "opnsense" {
  source = "../.."

  name                 = "fw-example"
  resource_group_name  = azurerm_resource_group.this.name
  location             = azurerm_resource_group.this.location
  wan_subnet_id        = azurerm_subnet.wan.id
  lan_subnet_id        = azurerm_subnet.lan.id
  lan_private_ip       = "10.100.1.4"
  admin_ssh_public_key = file(pathexpand(var.ssh_public_key_path))
  management_cidrs     = [var.management_cidr]

  accept_marketplace_terms = true
}

# Everything from the workload subnet leaves through the firewall LAN NIC.
resource "azurerm_route_table" "workload" {
  name                = "rt-workload"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  route {
    name                   = "default-via-opnsense"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = module.opnsense.lan_private_ip
  }
}

resource "azurerm_subnet_route_table_association" "workload" {
  subnet_id      = azurerm_subnet.workload.id
  route_table_id = azurerm_route_table.workload.id
}

output "firewall_public_ip" {
  value = module.opnsense.public_ip_address
}

output "firewall_gui" {
  value = "https://${module.opnsense.public_ip_address}/"
}
