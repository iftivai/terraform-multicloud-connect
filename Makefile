GCP_REGION ?= asia-south1
GCP_ZONE   ?= $(GCP_REGION)-a
ROUTER     ?= mesh-gcp-router
PEER       ?= bgp-aws-0

.PHONY: init up plan status chaos heal ping ssh-gcp down precheck precheck-down up-no-gcp down-no-gcp

init:
	terraform init

up: init
	terraform apply

plan:
	terraform plan

status:
	@gcloud compute routers get-status $(ROUTER) --region $(GCP_REGION) \
	  --flatten="result.bgpPeerStatus[]" \
	  --format="table(result.bgpPeerStatus.name,result.bgpPeerStatus.status,result.bgpPeerStatus.state,result.bgpPeerStatus.numLearnedRoutes)"
	@gcloud compute routers get-status $(ROUTER) --region $(GCP_REGION) \
	  --flatten="result.bestRoutes[]" \
	  --format="table(result.bestRoutes.destRange,result.bestRoutes.nextHopIp,result.bestRoutes.priority)"

chaos:
	gcloud compute routers update-bgp-peer $(ROUTER) --region $(GCP_REGION) \
	  --peer-name $(PEER) --no-enabled

heal:
	terraform apply -auto-approve -target='google_compute_router_peer.aws' -target='google_compute_router_peer.azure'

ping:
	gcloud compute ssh mesh-gcp-vm --zone $(GCP_ZONE) --tunnel-through-iap -- \
	  ping -O $$(terraform output -json vm_private_ips | python3 -c 'import sys,json;print(json.load(sys.stdin)["azure"])')

ssh-gcp:
	gcloud compute ssh mesh-gcp-vm --zone $(GCP_ZONE) --tunnel-through-iap

# cheap test, no gcp needed: transit gateway + 1 vpn connection + 2 azure public ips
precheck:
	terraform apply -target='aws_vpn_connection.azure[0]'

precheck-down:
	terraform destroy -target='aws_ec2_transit_gateway.tgw' -target='azurerm_resource_group.rg'

# aws <-> azure only, 4 of the 10 tunnels. azure gateway takes 30-45 min
up-no-gcp:
	terraform apply \
	  -target='aws_instance.vm' \
	  -target='aws_route.to_other_clouds' \
	  -target='aws_route_table_association.workload' \
	  -target='aws_ec2_transit_gateway_route_table_association.vpc' \
	  -target='aws_ec2_transit_gateway_route_table_propagation.vpc_to_vpn' \
	  -target='aws_ec2_transit_gateway_route_table_association.azure' \
	  -target='aws_ec2_transit_gateway_route_table_propagation.azure' \
	  -target='azurerm_virtual_network_gateway_connection.aws' \
	  -target='azurerm_linux_virtual_machine.vm' \
	  -target='azurerm_subnet_network_security_group_association.workload'

down-no-gcp:
	terraform destroy \
	  -target='aws_vpc.main' \
	  -target='aws_ec2_transit_gateway.tgw' \
	  -target='azurerm_resource_group.rg'

down:
	terraform destroy
