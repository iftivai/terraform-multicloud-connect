resource "azurerm_resource_group" "rg" {
  name     = "${var.name}-azure"
  location = var.azure_location
}

resource "azurerm_virtual_network" "main" {
  name                = "${var.name}-vnet"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = [var.clouds.azure.cidr]
}

resource "azurerm_subnet" "gateway" {
  name                 = "GatewaySubnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [cidrsubnet(var.clouds.azure.cidr, 11, 2040)] # 10.30.255.0/27
}

resource "azurerm_subnet" "workload" {
  name                 = "workload"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [cidrsubnet(var.clouds.azure.cidr, 8, 1)] # 10.30.1.0/24
}

# static IPs are known right away, so aws/gcp don't wait for the gateway
resource "azurerm_public_ip" "gw" {
  count               = 2
  name                = "${var.name}-vpngw-pip-${count.index}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
}

resource "azurerm_virtual_network_gateway" "gw" {
  name                = "${var.name}-vpngw"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  type                = "Vpn"
  vpn_type            = "RouteBased"
  sku                 = "VpnGw1AZ"
  generation          = "Generation1"
  active_active       = true
  bgp_enabled         = true

  dynamic "ip_configuration" {
    for_each = [0, 1]
    content {
      name                          = "vnetGatewayConfig${ip_configuration.value}"
      public_ip_address_id          = azurerm_public_ip.gw[ip_configuration.value].id
      private_ip_address_allocation = "Dynamic"
      subnet_id                     = azurerm_subnet.gateway.id
    }
  }

  bgp_settings {
    asn = var.clouds.azure.asn

    peering_addresses {
      ip_configuration_name = "vnetGatewayConfig0"
      apipa_addresses       = local.azure_apipa_inst0
    }
    peering_addresses {
      ip_configuration_name = "vnetGatewayConfig1"
      apipa_addresses       = local.azure_apipa_inst1
    }
  }
}

resource "azurerm_network_security_group" "workload" {
  name                = "${var.name}-workload-nsg"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "allow-mesh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = local.test_ports_cidr
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "workload" {
  subnet_id                 = azurerm_subnet.workload.id
  network_security_group_id = azurerm_network_security_group.workload.id
}

resource "azurerm_network_interface" "vm" {
  name                = "${var.name}-azure-vm-nic"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.workload.id
    private_ip_address_allocation = "Static"
    private_ip_address            = cidrhost(azurerm_subnet.workload.address_prefixes[0], 4) # 10.30.1.4
  }
}

resource "tls_private_key" "azure_vm" {
  algorithm = "ED25519"
}

resource "azurerm_linux_virtual_machine" "vm" {
  name                  = "${var.name}-azure-vm"
  location              = azurerm_resource_group.rg.location
  resource_group_name   = azurerm_resource_group.rg.name
  size                  = "Standard_DC2as_v5"
  zone                  = "1"
  secure_boot_enabled   = true
  vtpm_enabled          = true
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.vm.id]

  admin_ssh_key {
    username   = "azureuser"
    public_key = tls_private_key.azure_vm.public_key_openssh
  }

  os_disk {
    caching                  = "ReadWrite"
    storage_account_type     = "StandardSSD_LRS"
    security_encryption_type = "VMGuestStateOnly"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-confidential-vm-jammy"
    sku       = "22_04-lts-cvm"
    version   = "latest"
  }
}
