# APIs. disable_on_destroy = false: destroying HW10 must not switch off APIs
# that earlier homework still uses.
resource "google_project_service" "apis" {
  for_each = toset([
    "compute.googleapis.com",
    "sqladmin.googleapis.com",
    "secretmanager.googleapis.com",
    "pubsub.googleapis.com",
    "logging.googleapis.com",
    "storage.googleapis.com",
    "iam.googleapis.com",
  ])
  service            = each.key
  disable_on_destroy = false
}

# Service accounts: one for the web servers, one for the listener/client VM.
resource "google_service_account" "web" {
  account_id   = "hw10-web-sa"
  display_name = "CS528 HW10 web servers"
  depends_on   = [google_project_service.apis]
}

resource "google_service_account" "listener" {
  account_id   = "hw10-listener-sa"
  display_name = "CS528 HW10 Pub/Sub listener and test client"
  depends_on   = [google_project_service.apis]
}

# Project-level roles. google_project_iam_member only adds these bindings and
# removes exactly them on destroy; other members of the roles are untouched.
locals {
  project_roles = {
    "web-log"      = { sa = google_service_account.web.email, role = "roles/logging.logWriter" }
    "web-sql"      = { sa = google_service_account.web.email, role = "roles/cloudsql.client" }
    "listener-log" = { sa = google_service_account.listener.email, role = "roles/logging.logWriter" }
    "listener-sql" = { sa = google_service_account.listener.email, role = "roles/cloudsql.client" }
  }
}

resource "google_project_iam_member" "roles" {
  for_each = local.project_roles
  project  = var.project_id
  role     = each.value.role
  member   = "serviceAccount:${each.value.sa}"
}

# Read-only access to the reused HW2 bucket (only this binding is added/removed).
resource "google_storage_bucket_iam_member" "web_reads_data" {
  bucket = var.data_bucket
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.web.email}"
}
