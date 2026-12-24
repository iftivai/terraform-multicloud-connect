# azure active-active (2 instances) <-> 2 aws vpn connections x 2 tunnels = 4

resource "aws_customer_gateway" "azure" {
  count      = 2
  bgp_asn    = var.clouds.azure.asn
  ip_address = azurerm_public_ip.gw[count.index].ip_address
  type       = "ipsec.1"
  tags       = { Name = "${var.name}-cgw-azure-${count.index}" }
}

resource "aws_vpn_connection" "azure" {
  count                = 2
  transit_gateway_id   = aws_ec2_transit_gateway.tgw.id
  customer_gateway_id  = aws_customer_gateway.azure[count.index].id
  type                 = "ipsec.1"
  static_routes_only   = false
  tunnel1_inside_cidr  = local.tunnels["aws-azure-${2 * count.index}"]
  tunnel2_inside_cidr  = local.tunnels["aws-azure-${2 * count.index + 1}"]
  tunnel1_ike_versions = ["ikev2"]
  tunnel2_ike_versions = ["ikev2"]
  tags                 = { Name = "${var.name}-vpn-azure-${count.index}" }
}

resource "aws_ec2_transit_gateway_route_table_association" "azure" {
  count                          = 2
  transit_gateway_attachment_id  = aws_vpn_connection.azure[count.index].transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.vpn.id
}

resource "aws_ec2_transit_gateway_route_table_propagation" "azure" {
  count                          = 2
  transit_gateway_attachment_id  = aws_vpn_connection.azure[count.index].transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.vpc.id
}

locals {
  aws_azure_tunnel_ip = [
    aws_vpn_connection.azure[0].tunnel1_address, aws_vpn_connection.azure[0].tunnel2_address,
    aws_vpn_connection.azure[1].tunnel1_address, aws_vpn_connection.azure[1].tunnel2_address,
  ]
  aws_azure_psk = [
    aws_vpn_connection.azure[0].tunnel1_preshared_key, aws_vpn_connection.azure[0].tunnel2_preshared_key,
    aws_vpn_connection.azure[1].tunnel1_preshared_key, aws_vpn_connection.azure[1].tunnel2_preshared_key,
  ]
}

resource "azurerm_local_network_gateway" "aws" {
  count               = 4
  name                = "${var.name}-lng-aws-${count.index}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  gateway_address     = local.aws_azure_tunnel_ip[count.index]

  bgp_settings {
    asn                 = var.clouds.aws.asn
    bgp_peering_address = local.ip_a["aws-azure-${count.index}"]
  }
}

resource "azurerm_virtual_network_gateway_connection" "aws" {
  count                      = 4
  name                       = "${var.name}-conn-aws-${count.index}"
  location                   = azurerm_resource_group.rg.location
  resource_group_name        = azurerm_resource_group.rg.name
  type                       = "IPsec"
  connection_protocol        = "IKEv2"
  virtual_network_gateway_id = azurerm_virtual_network_gateway.gw.id
  local_network_gateway_id   = azurerm_local_network_gateway.aws[count.index].id
  shared_key                 = local.aws_azure_psk[count.index]
  bgp_enabled                = true

  # azure wants both, even if the tunnel only lands on one instance
  custom_bgp_addresses {
    primary   = local.ip_b["aws-azure-${count.index % 2}"]
    secondary = local.ip_b["aws-azure-${2 + count.index % 2}"]
  }
}
