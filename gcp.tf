resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "iap" {
  service            = "iap.googleapis.com"
  disable_on_destroy = false
}

resource "google_compute_network" "main" {
  name                    = "${var.name}-gcp"
  auto_create_subnetworks = false
  routing_mode            = "GLOBAL"
  depends_on              = [google_project_service.compute]
}

resource "google_compute_subnetwork" "workload" {
  name          = "${var.name}-gcp-workload"
  network       = google_compute_network.main.id
  region        = var.gcp_region
  ip_cidr_range = cidrsubnet(var.clouds.gcp.cidr, 8, 1) # 10.20.1.0/24
}

resource "google_compute_router" "router" {
  name    = "${var.name}-gcp-router"
  network = google_compute_network.main.id
  region  = var.gcp_region
  bgp {
    asn = var.clouds.gcp.asn
  }
}

resource "google_compute_ha_vpn_gateway" "gw" {
  name    = "${var.name}-gcp-havpn"
  network = google_compute_network.main.id
  region  = var.gcp_region
}

resource "google_compute_firewall" "mesh" {
  name          = "${var.name}-allow-mesh"
  network       = google_compute_network.main.id
  source_ranges = [local.test_ports_cidr]
  allow { protocol = "icmp" }
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_compute_firewall" "iap_ssh" {
  name          = "${var.name}-allow-iap-ssh"
  network       = google_compute_network.main.id
  source_ranges = ["35.235.240.0/20"]
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_service_account" "workload" {
  account_id   = "${var.name}-workload"
  display_name = "mesh workload"
}

resource "google_compute_instance" "vm" {
  name         = "${var.name}-gcp-vm"
  machine_type = "e2-micro"
  zone         = "${var.gcp_region}-a"

  boot_disk {
    initialize_params { image = "debian-cloud/debian-12" }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.workload.id
  }

  service_account {
    email  = google_service_account.workload.email
    scopes = ["cloud-platform"]
  }

  metadata = { enable-oslogin = "TRUE" }
}
