locals {
  image_publisher = "thefreebsdfoundation"

  bootstrap_args = join(" ", compact([
    var.opnsense_release,
    var.config_xml == null ? "" : base64encode(var.config_xml),
  ]))
}

# --- Marketplace terms of the FreeBSD image (once per subscription) ---------

resource "azurerm_marketplace_agreement" "freebsd" {
  count     = var.accept_marketplace_terms ? 1 : 0
  publisher = local.image_publisher
  offer     = var.freebsd_image.offer
  plan      = var.freebsd_image.sku
}

# --- WAN: public IP, NIC, NSG ---------------------------------------------

resource "azurerm_public_ip" "wan" {
  name                = "pip-${var.name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_network_interface" "wan" {
  name                           = "nic-${var.name}-wan"
  resource_group_name            = var.resource_group_name
  location                       = var.location
  ip_forwarding_enabled          = true
  accelerated_networking_enabled = var.accelerated_networking
  tags                           = var.tags

  ip_configuration {
    name                          = "wan"
    subnet_id                     = var.wan_subnet_id
    private_ip_address_allocation = var.wan_private_ip == null ? "Dynamic" : "Static"
    private_ip_address            = var.wan_private_ip
    public_ip_address_id          = azurerm_public_ip.wan.id
    primary                       = true
  }
}

resource "azurerm_network_security_group" "wan" {
  name                = "nsg-${var.name}-wan"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  security_rule {
    name                       = "allow-management"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = ["22", "443"]
    source_address_prefixes    = var.management_cidrs
    destination_address_prefix = "*"
  }

  dynamic "security_rule" {
    for_each = length(var.wan_inbound_ports) > 0 ? [1] : []
    content {
      name                       = "allow-published-services"
      priority                   = 200
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_ranges    = [for p in var.wan_inbound_ports : tostring(p)]
      source_address_prefix      = "Internet"
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_network_interface_security_group_association" "wan" {
  network_interface_id      = azurerm_network_interface.wan.id
  network_security_group_id = azurerm_network_security_group.wan.id
}

# --- LAN: NIC (next hop for the protected subnets) -------------------------

resource "azurerm_network_interface" "lan" {
  name                           = "nic-${var.name}-lan"
  resource_group_name            = var.resource_group_name
  location                       = var.location
  ip_forwarding_enabled          = true
  accelerated_networking_enabled = var.accelerated_networking
  tags                           = var.tags

  ip_configuration {
    name                          = "lan"
    subnet_id                     = var.lan_subnet_id
    private_ip_address_allocation = var.lan_private_ip == null ? "Dynamic" : "Static"
    private_ip_address            = var.lan_private_ip
  }
}

# --- VM: FreeBSD marketplace image, converted to OPNsense on first boot ---

resource "azurerm_linux_virtual_machine" "this" {
  name                  = var.name
  resource_group_name   = var.resource_group_name
  location              = var.location
  size                  = var.vm_size
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.wan.id, azurerm_network_interface.lan.id]
  tags                  = var.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.admin_ssh_public_key
  }

  os_disk {
    name                 = "disk-${var.name}-os"
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_type
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = local.image_publisher
    offer     = var.freebsd_image.offer
    sku       = var.freebsd_image.sku
    version   = var.freebsd_image.version
  }

  plan {
    publisher = local.image_publisher
    product   = var.freebsd_image.offer
    name      = var.freebsd_image.sku
  }

  # Serial console in the portal: the only way in if the firewall locks you out.
  boot_diagnostics {}

  lifecycle {
    # OPNsense owns the OS after bootstrap; do not let Terraform rebuild it
    # because of image or key drift.
    ignore_changes = [source_image_reference, admin_ssh_key]
  }

  depends_on = [azurerm_marketplace_agreement.freebsd]
}

# --- Bootstrap: install OPNsense, then reboot -----------------------------

resource "azurerm_virtual_machine_extension" "bootstrap" {
  name                       = "opnsense-bootstrap"
  virtual_machine_id         = azurerm_linux_virtual_machine.this.id
  publisher                  = "Microsoft.OSTCExtensions"
  type                       = "CustomScriptForLinux"
  type_handler_version       = "1.5"
  auto_upgrade_minor_version = false
  tags                       = var.tags

  protected_settings = jsonencode({
    commandToExecute = "echo '${filebase64("${path.module}/scripts/bootstrap.sh")}' | b64decode -r > /tmp/bootstrap.sh && sh /tmp/bootstrap.sh ${local.bootstrap_args}"
  })

  lifecycle {
    # Runs once. Re-running it on a live firewall would reinstall OPNsense.
    ignore_changes = [protected_settings]
  }
}
