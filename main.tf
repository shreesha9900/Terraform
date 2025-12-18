terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "4.26.0"
    }
  }
}

provider "azurerm" {
  subscription_id = var.subscription_id
  client_id       = var.client_id
  client_secret   = var.client_secret
  tenant_id       = var.tenant_id
  features {}
}

# Load VM data from CSV using Powershell
data "external" "vms_config" {
  program = ["powershell", "-File", "${path.module}/parse_vm_csv.ps1"]

}


locals {
  vms = jsondecode(data.external.vms_config.result.vms)
}


# Resource Group
resource "azurerm_resource_group" "main" {
  for_each = local.vms

  name     = each.value.resource_group_name
  location = each.value.location
}

# Virtual Network
resource "azurerm_virtual_network" "main" {
  for_each = local.vms

  name                = each.value.virtual_network_name
  address_space       = each.value.virtual_network_address
  location            = each.value.location
  resource_group_name = each.value.resource_group_name
}

# Subnet
resource "azurerm_subnet" "main" {
  for_each = local.vms

  name                 = each.value.subnet_name
  resource_group_name  = each.value.resource_group_name
  virtual_network_name = each.value.virtual_network_name
  address_prefixes     = each.value.subnet_address_prefixes
}

# NSG
resource "azurerm_network_security_group" "main" {
  for_each = local.vms

  name                = "${each.value.vm_name}-nsg"
  location            = each.value.location
  resource_group_name = each.value.resource_group_name

  security_rule {
    name                       = "RDP"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3389"
    source_address_prefix      = var.trusted_source_ip
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "DenyAllInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

# Associate NSG to Subnet
resource "azurerm_subnet_network_security_group_association" "main" {
  for_each = local.vms

  subnet_id                 = azurerm_subnet.main[each.key].id
  network_security_group_id = azurerm_network_security_group.main[each.key].id
}

# Network Interface
resource "azurerm_network_interface" "main" {
  for_each = local.vms

  name                = "${each.value.vm_name}-nic"
  location            = each.value.location
  resource_group_name = each.value.resource_group_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.main[each.key].id
    private_ip_address_allocation = "Dynamic"
  }
}

# Windows Virtual Machine
resource "azurerm_windows_virtual_machine" "main" {
  for_each               = local.vms
  name                   = each.value.vm_name
  location               = each.value.location
  resource_group_name    = each.value.resource_group_name
  network_interface_ids  = [azurerm_network_interface.main[each.key].id]
  size                   = each.value.vm_size
  admin_username         = each.value.admin_username
  admin_password         = each.value.admin_password

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = each.value.image_publisher
    offer     = each.value.image_offer
    sku       = each.value.image_sku
    version   = each.value.image_version
  }
}

# Output VM Names
output "vm_names" {
  value = [for vm in azurerm_windows_virtual_machine.main : vm.name]
}
