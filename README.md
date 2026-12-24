# three clouds, one network

AWS, GCP and Azure joined over private IPs with Terraform. 10 IPsec tunnels, BGP on all of them, and keyless identity from GCP to AWS and Azure.

This is the code from the video.

```mermaid
graph LR
  AWS["AWS<br/>transit gateway"] <-->|4 tunnels| GCP["GCP<br/>HA VPN + Cloud Router"]
  AWS <-->|4 tunnels| AZ["Azure<br/>active-active VPN gateway"]
  AZ <-->|2 tunnels| GCP
```

| cloud | cidr         | asn   | region       |
|-------|--------------|-------|--------------|
| aws   | 10.10.0.0/16 | 64512 | ap-south-1   |
| gcp   | 10.20.0.0/16 | 64514 | asia-south1  |
| azure | 10.30.0.0/16 | 65010 | centralindia |

Tunnel inside addresses come from 169.254.21.0/24, one /30 per tunnel.

## you need

- terraform >= 1.6, bash, make, python3
- aws, gcloud and az logged in, plus `gcloud auth application-default login`
- a GCP project with billing on, and an Azure subscription
- Azure quota for one `Standard_DC2as_v5` VM
- rights to create networks, VPNs and VMs in all three, IAM roles and S3 buckets in AWS, service accounts in GCP, role assignments and app registrations in Azure

## run

```bash
cp terraform.tfvars.example terraform.tfvars   # fill in project / subscription
make up        # azure gateway takes 30-45 min
make status    # bgp sessions and routes on the gcp router
make ping      # gcp vm -> azure vm
make chaos     # disables a live bgp peer (bgp-aws-0)
make heal      # terraform puts it back, no prompt
make down      # destroys everything
```

`make chaos PEER=bgp-azure-0` does the same on the Azure link. Don't run chaos on a network you care about.

The rest:

- `make init`, `make plan` - the usual
- `make ssh-gcp` - shell on the GCP VM through IAP
- `make precheck` / `make precheck-down` - small test without GCP: transit gateway, one VPN connection, two Azure public IPs
- `make up-no-gcp` / `make down-no-gcp` - AWS and Azure only, 4 of the 10 tunnels

Different GCP region? Pass it to make too: `make status GCP_REGION=europe-west1`.

## cost

VPN gateways, tunnels and transit gateway attachments bill by the hour, even when idle. Traffic between clouds costs extra. Check current prices, and run `make down` when you're done.

## files

| file | what's in it |
|------|--------------|
| `versions.tf` | providers, commented S3 backend |
| `variables.tf` | CIDRs, ASNs, regions, overlap checks |
| `locals.tf` | links, tunnel /30s, BGP addresses |
| `aws.tf` | VPC, transit gateway, VM, S3 bucket |
| `gcp.tf` | VPC, Cloud Router, HA VPN gateway, VM |
| `azure.tf` | VNet, VPN gateway, VM |
| `link_aws_gcp.tf` | 4 tunnels |
| `link_aws_azure.tf` | 4 tunnels |
| `link_azure_gcp.tf` | 2 tunnels |
| `identity.tf` | AWS role and Azure app for the GCP service account |
| `outputs.tf` | tunnel CIDRs, VM IPs, identity IDs |

## notes

- Each link has a fixed offset for its /30s. With a list index, adding a fourth cloud would renumber live tunnels and drop their BGP sessions.
- 65515 is Azure's default ASN. Leave it on two gateways and BGP drops the routes without an error, so the code rejects it.
- The transit gateway has two route tables. The VPN side only knows the VPC, so AWS never carries GCP to Azure traffic.
- The Azure gateway does pass routes on, so AWS also learns the GCP range through it as a longer path.
- PSKs and the Azure VM's SSH key end up in state. Use an encrypted, locked down backend, there's an S3 example in `versions.tf`.
- `make chaos` shuts a peer down cleanly. A link that just dies takes longer to notice, because DPD or the BGP hold timer has to run out first.

## license

[MIT](LICENSE)
