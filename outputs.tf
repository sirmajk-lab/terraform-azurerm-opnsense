output "vm_id" {
  description = "ID of the firewall VM."
  value       = azurerm_linux_virtual_machine.this.id
}

output "vm_name" {
  description = "Name of the firewall VM."
  value       = azurerm_linux_virtual_machine.this.name
}

output "public_ip_address" {
  description = "Public IP of the WAN interface: the egress address of everything behind the firewall."
  value       = azurerm_public_ip.wan.ip_address
}

output "wan_private_ip" {
  description = "Private IP of the WAN NIC (hn0)."
  value       = azurerm_network_interface.wan.private_ip_address
}

output "lan_private_ips" {
  description = "Private IP of each LAN NIC, by name. Use it as next_hop_in_ip_address in the route tables of that network."
  value       = { for k, nic in azurerm_network_interface.lan : k => nic.private_ip_address }
}

output "lan_interfaces" {
  description = "Each LAN by name: OPNsense device (hn1, hn2...), private IP and NIC ID."
  value = {
    for k, l in local.lans : k => {
      device     = l.device
      private_ip = azurerm_network_interface.lan[k].private_ip_address
      nic_id     = azurerm_network_interface.lan[k].id
    }
  }
}
