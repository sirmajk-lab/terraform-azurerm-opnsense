locals {
  # LAN NICs keyed by name; "device" is the interface name OPNsense will see.
  lans = {
    for i, l in var.lan_interfaces : l.name => merge(l, { device = "hn${i + 1}" })
  }

  # NIC order on the VM decides hn0, hn1, hn2...: WAN first, then LANs as given.
  nic_ids = concat(
    [azurerm_network_interface.wan.id],
    [for l in var.lan_interfaces : azurerm_network_interface.lan[l.name].id],
  )

  # --- Initial config.xml -------------------------------------------------

  # OPNsense names the first LAN "lan" and the next ones "opt1", "opt2"...
  config_lans = [
    for i, l in var.lan_interfaces : {
      key           = i == 0 ? "lan" : "opt${i}"
      device        = "hn${i + 1}"
      descr         = upper(l.name)
      ip            = azurerm_network_interface.lan[l.name].private_ip_address
      prefix_length = split("/", data.azurerm_subnet.lan[l.name].address_prefixes[0])[1]
      routes        = l.routes
      # Azure answers on the first host address of every subnet.
      gateway_ip   = cidrhost(data.azurerm_subnet.lan[l.name].address_prefixes[0], 1)
      gateway_name = "${upper(replace(l.name, "-", "_"))}_GW"
      gateway_uuid = uuidv5("url", "opnsense:${var.name}:gateway:${l.name}")
    }
  ]

  config_routes = flatten([
    for l in local.config_lans : [
      for r in l.routes : {
        network = r
        gateway = l.gateway_name
        descr   = l.descr
        uuid    = uuidv5("url", "opnsense:${var.name}:route:${r}")
      }
    ]
  ])

  default_config_xml = templatefile("${path.module}/templates/config.xml.tftpl", {
    hostname                 = coalesce(var.hostname, var.name)
    domain                   = var.domain
    root_password_hash       = bcrypt(var.admin_password, 10)
    root_authorized_keys_b64 = base64encode(trimspace(var.admin_ssh_public_key))
    management_cidrs         = var.management_cidrs
    public_ip                = azurerm_public_ip.wan.ip_address
    lans                     = local.config_lans
    routes                   = local.config_routes
  })

  config_xml = coalesce(var.config_xml, local.default_config_xml)
}

# Address prefix of each LAN subnet: netmask and Azure gateway for config.xml.
data "azurerm_subnet" "lan" {
  for_each = local.lans

  # /subscriptions/<s>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>
  name                 = split("/", each.value.subnet_id)[10]
  virtual_network_name = split("/", each.value.subnet_id)[8]
  resource_group_name  = split("/", each.value.subnet_id)[4]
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

# --- LAN: one NIC per trusted network (next hop for its subnets) -----------

resource "azurerm_network_interface" "lan" {
  for_each = local.lans

  name                           = "nic-${var.name}-${each.key}"
  resource_group_name            = var.resource_group_name
  location                       = var.location
  ip_forwarding_enabled          = true
  accelerated_networking_enabled = var.accelerated_networking
  tags                           = var.tags

  ip_configuration {
    name                          = each.key
    subnet_id                     = each.value.subnet_id
    private_ip_address_allocation = each.value.private_ip == null ? "Dynamic" : "Static"
    private_ip_address            = each.value.private_ip
  }
}

# --- VM from the OPNsense image -------------------------------------------

resource "azurerm_linux_virtual_machine" "this" {
  name                  = var.name
  resource_group_name   = var.resource_group_name
  location              = var.location
  size                  = var.vm_size
  admin_username        = var.admin_username
  network_interface_ids = local.nic_ids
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

  source_image_id = var.source_image_id

  # The image's first-boot hook reports the VM ready and installs this
  # config.xml (read from the instance metadata service). The Azure agent in
  # the image only reports the VM status. Extensions are off: Azure ships
  # them as Linux programs, which do not run on OPNsense (FreeBSD).
  user_data                  = base64encode(local.config_xml)
  provision_vm_agent         = true
  allow_extension_operations = false

  # Serial console in the portal: the only way in if the firewall locks you out.
  boot_diagnostics {}

  lifecycle {
    # OPNsense owns its configuration after the first boot (config.xml is
    # read once). A newer image or an edited config must not rebuild the VM.
    ignore_changes = [source_image_id, admin_ssh_key, user_data]
  }
}
