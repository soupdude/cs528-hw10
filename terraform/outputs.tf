output "lb_ip" {
  description = "Load balancer address (send all test traffic here)."
  value       = google_compute_address.lb.address
}

output "web_vms" {
  description = "Web-server VM name => zone."
  value       = { for k, vm in google_compute_instance.web : vm.name => vm.zone }
}

output "listener_vm" {
  value = { name = google_compute_instance.listener.name, zone = google_compute_instance.listener.zone }
}

output "backend_service" {
  value = google_compute_region_backend_service.web.name
}

output "region" {
  value = var.region
}

output "db_instance" {
  value = google_sql_database_instance.hw10.name
}

output "db_connection_name" {
  value = google_sql_database_instance.hw10.connection_name
}

output "code_bucket" {
  value = google_storage_bucket.code.name
}

output "pubsub" {
  value = { topic = google_pubsub_topic.forbidden.name, subscription = google_pubsub_subscription.forbidden.name }
}

output "http_client_uploaded" {
  value = length(google_storage_bucket_object.http_client) > 0
}
