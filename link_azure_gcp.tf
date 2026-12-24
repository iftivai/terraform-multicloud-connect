# gcp ha vpn <-> azure active-active = 2 tunnels. azure .1, gcp .2

resource "random_password" "azure_gcp_psk" {
  count   = 2
  length  = 40
  special = false
}

resource "google_compute_external_vpn_gateway" "azure" {
  name            = "${var.name}-peer-azure"
  redundancy_type = "TWO_IPS_REDUNDANCY"

  dynamic "interface" {
    for_each = [0, 1]
    content {
      id         = interface.value
      ip_address = azurerm_public_ip.gw[interface.value].ip_address
    }
  }
}

resource "google_compute_vpn_tunnel" "azure" {
  count                           = 2
  name                            = "${var.name}-tun-azure-${count.index}"
  region                          = var.gcp_region
  vpn_gateway                     = google_compute_ha_vpn_gateway.gw.id
  vpn_gateway_interface           = count.index
  peer_external_gateway           = google_compute_external_vpn_gateway.azure.id
  peer_external_gateway_interface = count.index
  shared_secret                   = random_password.azure_gcp_psk[count.index].result
  router                          = google_compute_router.router.id
  ike_version                     = 2
}

resource "google_compute_router_interface" "azure" {
  count      = 2
  name       = "if-azure-${count.index}"
  router     = google_compute_router.router.name
  region     = var.gcp_region
  ip_range   = "${local.ip_b["azure-gcp-${count.index}"]}/30"
  vpn_tunnel = google_compute_vpn_tunnel.azure[count.index].name
}

resource "google_compute_router_peer" "azure" {
  count           = 2
  name            = "bgp-azure-${count.index}"
  router          = google_compute_router.router.name
  region          = var.gcp_region
  interface       = google_compute_router_interface.azure[count.index].name
  peer_ip_address = local.ip_a["azure-gcp-${count.index}"]
  peer_asn        = var.clouds.azure.asn
}

resource "azurerm_local_network_gateway" "gcp" {
  count               = 2
  name                = "${var.name}-lng-gcp-${count.index}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  gateway_address     = google_compute_ha_vpn_gateway.gw.vpn_interfaces[count.index].ip_address

  bgp_settings {
    asn                 = var.clouds.gcp.asn
    bgp_peering_address = local.ip_b["azure-gcp-${count.index}"]
  }
}

resource "azurerm_virtual_network_gateway_connection" "gcp" {
  count                      = 2
  name                       = "${var.name}-conn-gcp-${count.index}"
  location                   = azurerm_resource_group.rg.location
  resource_group_name        = azurerm_resource_group.rg.name
  type                       = "IPsec"
  connection_protocol        = "IKEv2"
  virtual_network_gateway_id = azurerm_virtual_network_gateway.gw.id
  local_network_gateway_id   = azurerm_local_network_gateway.gcp[count.index].id
  shared_key                 = random_password.azure_gcp_psk[count.index].result
  bgp_enabled                = true

  custom_bgp_addresses {
    primary   = local.ip_a["azure-gcp-0"]
    secondary = local.ip_a["azure-gcp-1"]
  }
}
