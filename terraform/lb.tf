# Regional external passthrough Network Load Balancer (as recommended in HW8):
#   reserved IP -> forwarding rule :80 -> backend service -> 2 zonal instance groups
# Passthrough keeps the client's real source IP and sends each new TCP connection
# to a healthy VM, so curl and the test clients see both zones.

resource "google_compute_instance_group" "web" {
  for_each  = local.web_zones
  name      = "hw10-web-ig-${each.key}"
  zone      = each.value
  instances = [google_compute_instance.web[each.key].self_link]

  named_port {
    name = "http"
    port = 80
  }
}

# Fast health check for HW8's one-minute failover target: a backend is marked
# unhealthy after 2 failed probes 2 s apart (about 4-6 s), healthy after 2 good ones.
# /healthz is answered by server.py without logging or storing it.
resource "google_compute_region_health_check" "web" {
  name                = "hw10-web-hc"
  region              = var.region
  check_interval_sec  = 2
  timeout_sec         = 2
  healthy_threshold   = 2
  unhealthy_threshold = 2

  http_health_check {
    port         = 80
    request_path = "/healthz"
  }
  depends_on = [google_project_service.apis]
}

resource "google_compute_region_backend_service" "web" {
  name                            = "hw10-web-backend"
  region                          = var.region
  protocol                        = "TCP"
  load_balancing_scheme           = "EXTERNAL"
  health_checks                   = [google_compute_region_health_check.web.id]
  session_affinity                = "NONE"
  connection_draining_timeout_sec = 0

  dynamic "backend" {
    for_each = google_compute_instance_group.web
    content {
      group          = backend.value.id
      balancing_mode = "CONNECTION"
    }
  }
}

resource "google_compute_address" "lb" {
  name         = "hw10-lb-ip"
  region       = var.region
  address_type = "EXTERNAL"
  depends_on   = [google_project_service.apis]
}

resource "google_compute_forwarding_rule" "web" {
  name                  = "hw10-web-fr"
  region                = var.region
  load_balancing_scheme = "EXTERNAL"
  ip_address            = google_compute_address.lb.address
  ip_protocol           = "TCP"
  port_range            = "80"
  backend_service       = google_compute_region_backend_service.web.id
}
