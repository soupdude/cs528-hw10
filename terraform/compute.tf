locals {
  web_zones = { a = var.web_zones[0], b = var.web_zones[1] }

  # Settings every VM reads from its metadata at boot.
  common_metadata = {
    project            = var.project_id
    code-bucket        = google_storage_bucket.code.name
    code-hash          = local.code_hash
    db-connection-name = google_sql_database_instance.hw10.connection_name
    db-name            = google_sql_database.hw10.name
    db-user            = google_sql_user.app.name
    db-secret          = google_secret_manager_secret.db_pass.secret_id
  }

}

# Two web servers, in different zones of the same region.
resource "google_compute_instance" "web" {
  for_each     = local.web_zones
  name         = "hw10-web-${each.key}"
  zone         = each.value
  machine_type = var.machine_type
  tags         = ["hw10-web", "hw10-ssh"]

  boot_disk {
    auto_delete = true # boot disk is deleted with the VM
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
    }
  }

  network_interface {
    network = var.network
    access_config {} # ephemeral external IP for apt/pip (no reserved IP)
  }

  service_account {
    email  = google_service_account.web.email
    scopes = ["cloud-platform"]
  }

  metadata = merge(local.common_metadata, {
    startup-script = file("${local.repo}/scripts/startup-web.sh")
    data-bucket    = var.data_bucket
    data-prefix    = var.data_prefix
    topic          = google_pubsub_topic.forbidden.name
  })

  allow_stopping_for_update = true
  # Everything the apps need must exist (with permissions) before the VM boots.
  depends_on = [
    google_storage_bucket_object.code,
    google_storage_bucket_object.http_client,
    google_storage_bucket_iam_member.code_readers,
    google_storage_bucket_iam_member.web_reads_data,
    google_project_iam_member.roles,
    google_secret_manager_secret_version.db_pass,
    google_secret_manager_secret_iam_member.db_pass_readers,
    google_pubsub_topic_iam_member.web_publishes,
    google_pubsub_subscription_iam_member.listener_subscribes,
  ]
}

# Pub/Sub listener; also the VM that runs the http-client (separate from the web servers).
resource "google_compute_instance" "listener" {
  name         = "hw10-listener"
  zone         = var.listener_zone
  machine_type = var.machine_type
  tags         = ["hw10-ssh"]

  boot_disk {
    auto_delete = true
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 10
    }
  }

  network_interface {
    network = var.network
    access_config {}
  }

  service_account {
    email  = google_service_account.listener.email
    scopes = ["cloud-platform"]
  }

  metadata = merge(local.common_metadata, {
    startup-script = file("${local.repo}/scripts/startup-listener.sh")
    subscription   = google_pubsub_subscription.forbidden.name
    lb-ip          = google_compute_address.lb.address
  })

  allow_stopping_for_update = true
  # Everything the apps need must exist (with permissions) before the VM boots.
  depends_on = [
    google_storage_bucket_object.code,
    google_storage_bucket_object.http_client,
    google_storage_bucket_iam_member.code_readers,
    google_storage_bucket_iam_member.web_reads_data,
    google_project_iam_member.roles,
    google_secret_manager_secret_version.db_pass,
    google_secret_manager_secret_iam_member.db_pass_readers,
    google_pubsub_topic_iam_member.web_publishes,
    google_pubsub_subscription_iam_member.listener_subscribes,
  ]
}

resource "google_compute_firewall" "http" {
  name          = "hw10-allow-http"
  network       = var.network
  direction     = "INGRESS"
  source_ranges = ["0.0.0.0/0"] # clients through the passthrough LB, and LB health probes
  target_tags   = ["hw10-web"]
  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
  depends_on = [google_project_service.apis]
}

resource "google_compute_firewall" "ssh" {
  name          = "hw10-allow-ssh"
  network       = var.network
  direction     = "INGRESS"
  source_ranges = var.ssh_source_ranges
  target_tags   = ["hw10-ssh"]
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
  depends_on = [google_project_service.apis]
}
