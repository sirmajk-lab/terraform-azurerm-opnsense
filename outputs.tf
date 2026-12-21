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

output "lan_private_ip" {
  description = "Private IP of the LAN NIC (hn1). Use it as next_hop_in_ip_address in route tables."
  value       = azurerm_network_interface.lan.private_ip_address
}
