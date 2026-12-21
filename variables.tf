variable "name" {
  description = "Base name of the firewall VM. Used as a prefix for its NICs, public IP, NSG and disk."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9-]{1,50}$", var.name))
    error_message = "Use 1-50 letters, digits or hyphens."
  }
}

variable "resource_group_name" {
  description = "Name of an existing resource group to deploy into."
  type        = string
}

variable "location" {
  description = "Azure region, e.g. polandcentral or westeurope."
  type        = string
}

variable "wan_subnet_id" {
  description = "ID of the subnet for the WAN (untrusted, internet-facing) interface hn0."
  type        = string
}

variable "lan_interfaces" {
  description = <<-EOT
    Trusted (LAN) interfaces, in order: the first is hn1 (OPNsense LAN), the
    next ones hn2, hn3... (OPT1, OPT2...). Each needs its own subnet.
    private_ip is recommended, because it is the next hop in route tables.
    The VM size limits the number of NICs (WAN + LANs), see README.
  EOT
  type = list(object({
    name       = string
    subnet_id  = string
    private_ip = optional(string)
  }))

  validation {
    condition     = length(var.lan_interfaces) >= 1 && length(var.lan_interfaces) <= 7
    error_message = "Give 1 to 7 LAN interfaces."
  }

  validation {
    condition     = length(distinct([for l in var.lan_interfaces : l.name])) == length(var.lan_interfaces)
    error_message = "LAN interface names must be unique."
  }

  validation {
    condition     = alltrue([for l in var.lan_interfaces : can(regex("^[a-z0-9-]{1,20}$", l.name))])
    error_message = "LAN interface names: 1-20 lowercase letters, digits or hyphens."
  }
}

variable "wan_private_ip" {
  description = "Static private IP for the WAN NIC. null = dynamic."
  type        = string
  default     = null
}

variable "vm_size" {
  description = "VM size. Standard_B2as_v2 is enough for a small office; use Standard_D2as_v5 or larger for steady throughput."
  type        = string
  default     = "Standard_B2as_v2"
}

variable "admin_username" {
  description = "Initial FreeBSD admin user (used only until OPNsense takes over)."
  type        = string
  default     = "azureuser"
}

variable "admin_ssh_public_key" {
  description = "SSH public key (OpenSSH format) for the initial admin user."
  type        = string
}

variable "management_cidrs" {
  description = "Source CIDRs allowed to reach SSH (22) and the web GUI (443) on the WAN public IP."
  type        = list(string)

  validation {
    condition     = length(var.management_cidrs) > 0 && !contains(var.management_cidrs, "0.0.0.0/0")
    error_message = "Give at least one CIDR and do not open management to 0.0.0.0/0."
  }
}

variable "wan_inbound_ports" {
  description = "Extra TCP ports opened from the internet on the WAN NIC, for services published by port forwarding (DNAT), e.g. [80, 443] for a WAF behind the firewall. Note: 443 here also exposes the GUI unless it is moved to another port."
  type        = list(number)
  default     = []
}

variable "opnsense_release" {
  description = "Base OPNsense release installed by opnsense-bootstrap. Its FreeBSD major version must match freebsd_image (26.1 = FreeBSD 14). It is only a stepping stone: see opnsense_upgrade_to."
  type        = string
  default     = "26.1"

  validation {
    condition     = can(regex("^[0-9]{2}\\.[17]$", var.opnsense_release))
    error_message = "Use a major release like 26.1."
  }
}

variable "opnsense_upgrade_to" {
  description = <<-EOT
    What to do after the base release boots:
    "latest" - minor updates, then major upgrades while one is offered (e.g. 26.1 -> 26.7, FreeBSD 14 -> 15);
    "26.7"   - the same, but stop at this major release;
    "none"   - minor updates of the base release only (not recommended: an old major release gets no security fixes).
    Each step reboots the VM; allow about 30-40 minutes before the firewall is final.
  EOT
  type        = string
  default     = "latest"

  validation {
    condition     = can(regex("^(latest|none|[0-9]{2}\\.[17])$", var.opnsense_upgrade_to))
    error_message = "Use \"latest\", \"none\" or a major release like 26.7."
  }
}

variable "freebsd_image" {
  description = "FreeBSD Foundation marketplace image the VM starts from before OPNsense is installed."
  type = object({
    offer   = string
    sku     = string
    version = optional(string, "latest")
  })
  default = {
    offer = "freebsd-14_5"
    sku   = "14_5-release-amd64-gen2-ufs"
  }
}

variable "accept_marketplace_terms" {
  description = "Accept the FreeBSD image marketplace terms in the subscription. Set false if they are already accepted (the resource fails if it exists)."
  type        = bool
  default     = false
}

variable "config_xml" {
  description = "Optional OPNsense config.xml content applied before the first boot (hn0 = WAN, hn1 = LAN, hn2... = OPT1..., all DHCP). null = OPNsense defaults."
  type        = string
  default     = null
  sensitive   = true
}

variable "os_disk_type" {
  description = "Managed disk type of the OS disk."
  type        = string
  default     = "StandardSSD_LRS"
}

variable "os_disk_size_gb" {
  description = "OS disk size in GB."
  type        = number
  default     = 32
}

variable "accelerated_networking" {
  description = "Enable accelerated networking on all NICs (check that the VM size supports it)."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags added to every resource."
  type        = map(string)
  default     = {}
}
