output "links" {
  value = local.links
}

output "tunnel_inside_cidrs" {
  value = local.tunnels
}

output "vm_private_ips" {
  value = {
    aws   = aws_instance.vm.private_ip
    gcp   = google_compute_instance.vm.network_interface[0].network_ip
    azure = azurerm_network_interface.vm.private_ip_address
  }
}

output "gcp_router" {
  value = google_compute_router.router.name
}

output "gcp_sa_unique_id" {
  value = google_service_account.workload.unique_id
}

output "aws_role_arn" {
  value = aws_iam_role.gcp_workload.arn
}

output "azure_client_id" {
  value = azuread_application.gcp_workload.client_id
}

output "azure_tenant_id" {
  value = azuread_service_principal.gcp_workload.application_tenant_id
}
