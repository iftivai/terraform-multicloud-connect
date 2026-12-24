# gcp ha vpn (2 ifaces) <-> 2 aws vpn connections x 2 tunnels = 4
# order: gcp gateway -> aws cgw/vpn -> gcp tunnels. no cycle.

resource "aws_customer_gateway" "gcp" {
  count      = 2
  bgp_asn    = var.clouds.gcp.asn
  ip_address = google_compute_ha_vpn_gateway.gw.vpn_interfaces[count.index].ip_address
  type       = "ipsec.1"
  tags       = { Name = "${var.name}-cgw-gcp-${count.index}" }
}

resource "aws_vpn_connection" "gcp" {
  count               = 2
  transit_gateway_id  = aws_ec2_transit_gateway.tgw.id
  customer_gateway_id = aws_customer_gateway.gcp[count.index].id
  type                = "ipsec.1"
  static_routes_only  = false

  tunnel1_inside_cidr  = local.tunnels["aws-gcp-${2 * count.index}"]
  tunnel2_inside_cidr  = local.tunnels["aws-gcp-${2 * count.index + 1}"]
  tunnel1_ike_versions = ["ikev2"]
  tunnel2_ike_versions = ["ikev2"]

  tags = { Name = "${var.name}-vpn-gcp-${count.index}" }
}

resource "aws_ec2_transit_gateway_route_table_association" "gcp" {
  count                          = 2
  transit_gateway_attachment_id  = aws_vpn_connection.gcp[count.index].transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.vpn.id
}

resource "aws_ec2_transit_gateway_route_table_propagation" "gcp" {
  count                          = 2
  transit_gateway_attachment_id  = aws_vpn_connection.gcp[count.index].transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.vpc.id
}

locals {
  aws_gcp_tunnel_ip = [
    aws_vpn_connection.gcp[0].tunnel1_address, aws_vpn_connection.gcp[0].tunnel2_address,
    aws_vpn_connection.gcp[1].tunnel1_address, aws_vpn_connection.gcp[1].tunnel2_address,
  ]
  aws_gcp_psk = [
    aws_vpn_connection.gcp[0].tunnel1_preshared_key, aws_vpn_connection.gcp[0].tunnel2_preshared_key,
    aws_vpn_connection.gcp[1].tunnel1_preshared_key, aws_vpn_connection.gcp[1].tunnel2_preshared_key,
  ]
}

resource "google_compute_external_vpn_gateway" "aws" {
  name            = "${var.name}-peer-aws"
  redundancy_type = "FOUR_IPS_REDUNDANCY"

  dynamic "interface" {
    for_each = range(4)
    content {
      id         = interface.value
      ip_address = local.aws_gcp_tunnel_ip[interface.value]
    }
  }
}

resource "google_compute_vpn_tunnel" "aws" {
  count                           = 4
  name                            = "${var.name}-tun-aws-${count.index}"
  region                          = var.gcp_region
  vpn_gateway                     = google_compute_ha_vpn_gateway.gw.id
  vpn_gateway_interface           = floor(count.index / 2)
  peer_external_gateway           = google_compute_external_vpn_gateway.aws.id
  peer_external_gateway_interface = count.index
  shared_secret                   = local.aws_gcp_psk[count.index]
  router                          = google_compute_router.router.id
  ike_version                     = 2
}

resource "google_compute_router_interface" "aws" {
  count      = 4
  name       = "if-aws-${count.index}"
  router     = google_compute_router.router.name
  region     = var.gcp_region
  ip_range   = "${local.ip_b["aws-gcp-${count.index}"]}/30" # aws .1, gcp .2
  vpn_tunnel = google_compute_vpn_tunnel.aws[count.index].name
}

resource "google_compute_router_peer" "aws" {
  count           = 4
  name            = "bgp-aws-${count.index}"
  router          = google_compute_router.router.name
  region          = var.gcp_region
  interface       = google_compute_router_interface.aws[count.index].name
  peer_ip_address = local.ip_a["aws-gcp-${count.index}"]
  peer_asn        = var.clouds.aws.asn
  enable          = true
}
