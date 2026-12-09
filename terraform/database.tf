# Temporary Cloud SQL instance for HW10 (destroyed with terraform destroy).
# The random suffix avoids Cloud SQL's ~1 week block on reusing a deleted name.
resource "random_id" "db_suffix" {
  byte_length = 2
}

resource "random_password" "db" {
  length  = 24
  special = false
}

resource "google_sql_database_instance" "hw10" {
  name                = "hw10-db-${random_id.db_suffix.hex}"
  region              = var.region
  database_version    = "MYSQL_8_0"
  deletion_protection = false # so terraform destroy can delete it

  settings {
    tier              = var.db_tier
    edition           = "ENTERPRISE"
    availability_type = "ZONAL"
    disk_size         = 10
    disk_type         = "PD_SSD"

    backup_configuration {
      enabled = false
    }

    ip_configuration {
      # Public IP, but no authorised networks: only the Cloud SQL connector
      # (IAM-checked, TLS) can reach it.
      ipv4_enabled = true
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_sql_database" "hw10" {
  name            = "hw10"
  instance        = google_sql_database_instance.hw10.name
  deletion_policy = "ABANDON" # removed together with the instance
}

resource "google_sql_user" "app" {
  name            = "hw10app"
  instance        = google_sql_database_instance.hw10.name
  host            = "%"
  password        = random_password.db.result
  deletion_policy = "ABANDON" # removed together with the instance
}

# The password lives in Secret Manager; VMs read it with their service account.
resource "google_secret_manager_secret" "db_pass" {
  secret_id = "hw10-db-pass"
  replication {
    auto {}
  }
  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "db_pass" {
  secret      = google_secret_manager_secret.db_pass.id
  secret_data = random_password.db.result
}

resource "google_secret_manager_secret_iam_member" "db_pass_readers" {
  for_each = {
    web      = google_service_account.web.email
    listener = google_service_account.listener.email
  }
  secret_id = google_secret_manager_secret.db_pass.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${each.value}"
}
