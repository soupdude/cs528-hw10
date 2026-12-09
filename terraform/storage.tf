# HW10 code bucket. The VMs copy their code from here at boot.
# force_destroy lets terraform destroy remove it with its objects.
resource "google_storage_bucket" "code" {
  name                        = "${var.project_id}-hw10-code"
  location                    = var.region
  uniform_bucket_level_access = true
  force_destroy               = true
  depends_on                  = [google_project_service.apis]
}

locals {
  repo = "${path.module}/.."
  code_files = {
    "app/server.py"             = "${local.repo}/app/server.py"
    "app/db.py"                 = "${local.repo}/app/db.py"
    "app/requirements.txt"      = "${local.repo}/app/requirements.txt"
    "listener/listener.py"      = "${local.repo}/listener/listener.py"
    "listener/show_db.py"       = "${local.repo}/listener/show_db.py"
    "listener/requirements.txt" = "${local.repo}/listener/requirements.txt"
    "scripts/lb_client.py"      = "${local.repo}/scripts/lb_client.py"
  }
  http_client = "${local.repo}/client/http-client"

  # Changes whenever any code file changes; stored in VM metadata so it is visible
  # which version a VM was given.
  code_hash = md5(join(",", [for k in sort(keys(local.code_files)) : filemd5(local.code_files[k])]))
}

resource "google_storage_bucket_object" "code" {
  for_each = local.code_files
  bucket   = google_storage_bucket.code.name
  name     = each.key
  source   = each.value
}

# The course's http-client binary (not committed to git). Uploaded if present.
resource "google_storage_bucket_object" "http_client" {
  count  = fileexists(local.http_client) ? 1 : 0
  bucket = google_storage_bucket.code.name
  name   = "client/http-client"
  source = local.http_client
}

resource "google_storage_bucket_iam_member" "code_readers" {
  for_each = {
    web      = google_service_account.web.email
    listener = google_service_account.listener.email
  }
  bucket = google_storage_bucket.code.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${each.value}"
}
