# gcp SA -> aws + azure, google id tokens only. no keys
resource "aws_iam_role" "gcp_workload" {
  name = "${var.name}-gcp-workload"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = "accounts.google.com" }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          # aws maps :aud to azp, :oaud to aud
          "accounts.google.com:aud"  = google_service_account.workload.unique_id
          "accounts.google.com:oaud" = google_service_account.workload.unique_id
          "accounts.google.com:sub"  = google_service_account.workload.unique_id
        }
      }
    }]
  })

  max_session_duration = 3600
}

resource "aws_iam_role_policy" "s3_read" {
  name = "s3-read"
  role = aws_iam_role.gcp_workload.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:ListBucket"]
      Resource = [aws_s3_bucket.demo.arn, "${aws_s3_bucket.demo.arn}/*"]
    }]
  })
}

resource "azuread_application" "gcp_workload" {
  display_name = "${var.name}-gcp-workload"
}

resource "azuread_service_principal" "gcp_workload" {
  client_id = azuread_application.gcp_workload.client_id
}

resource "azuread_application_federated_identity_credential" "gcp" {
  application_id = azuread_application.gcp_workload.id
  display_name   = "gcp-${google_service_account.workload.account_id}"
  issuer         = "https://accounts.google.com"
  subject        = google_service_account.workload.unique_id
  audiences      = ["api://AzureADTokenExchange"]
}

resource "azurerm_role_assignment" "gcp_reader" {
  scope                = azurerm_resource_group.rg.id
  role_definition_name = "Reader"
  principal_id         = azuread_service_principal.gcp_workload.object_id
}
