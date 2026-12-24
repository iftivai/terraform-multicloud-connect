locals {
  cloud_names = sort(keys(var.clouds))
  n           = length(local.cloud_names)

  # full mesh, one entry per pair. < only works on numbers, hence the indexes
  links = {
    for p in setproduct(range(local.n), range(local.n)) :
    "${local.cloud_names[p[0]]}-${local.cloud_names[p[1]]}" => {
      a = local.cloud_names[p[0]]
      b = local.cloud_names[p[1]]
    } if p[0] < p[1]
  }

  tunnel_count = {
    "aws-gcp"   = 4
    "aws-azure" = 4
    "azure-gcp" = 2
  }

  # fixed, not index based. new link = next free block (12, 16, ...)
  link_offset = {
    "aws-gcp"   = 0
    "aws-azure" = 4
    "azure-gcp" = 8
  }

  tunnels = merge([
    for l, _ in local.links : {
      for i in range(local.tunnel_count[l]) :
      "${l}-${i}" => cidrsubnet(var.inside_supernet, 6, local.link_offset[l] + i)
    }
  ]...)

  # first name in the link key gets .1, second gets .2 (aws always takes .1)
  ip_a = { for k, cidr in local.tunnels : k => cidrhost(cidr, 1) }
  ip_b = { for k, cidr in local.tunnels : k => cidrhost(cidr, 2) }

  # inst0: aws conn 0 + gcp tun 0, inst1: aws conn 1 + gcp tun 1
  azure_apipa_inst0 = [local.ip_b["aws-azure-0"], local.ip_b["aws-azure-1"], local.ip_a["azure-gcp-0"]]
  azure_apipa_inst1 = [local.ip_b["aws-azure-2"], local.ip_b["aws-azure-3"], local.ip_a["azure-gcp-1"]]

  test_ports_cidr = "10.0.0.0/8"
}

resource "terraform_data" "mesh_guard" {
  lifecycle {
    precondition {
      condition     = alltrue([for l in keys(local.links) : contains(keys(local.link_offset), l) && contains(keys(local.tunnel_count), l)])
      error_message = "missing link_offset / tunnel_count for a link"
    }
    precondition {
      condition     = length(distinct(values(local.link_offset))) == length(local.link_offset)
      error_message = "duplicate link_offset"
    }
    precondition {
      condition     = alltrue([for l, c in local.tunnel_count : c <= 4])
      error_message = "max 4 tunnels per link"
    }
  }
}

check "inside_range_is_azure_compatible" {
  assert {
    condition     = alltrue([for c in values(local.tunnels) : startswith(c, "169.254.21.") || startswith(c, "169.254.22.")])
    error_message = "azure APIPA must be in 169.254.21.0 - 169.254.22.255"
  }
}
