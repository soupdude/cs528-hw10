# New topic/subscription for HW10, separate from HW4's forbidden-requests/forbidden-sub.
resource "google_pubsub_topic" "forbidden" {
  name       = "hw10-forbidden-requests"
  depends_on = [google_project_service.apis]
}

resource "google_pubsub_subscription" "forbidden" {
  name                 = "hw10-forbidden-sub"
  topic                = google_pubsub_topic.forbidden.id
  ack_deadline_seconds = 20
}

resource "google_pubsub_topic_iam_member" "web_publishes" {
  topic  = google_pubsub_topic.forbidden.id
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:${google_service_account.web.email}"
}

resource "google_pubsub_subscription_iam_member" "listener_subscribes" {
  subscription = google_pubsub_subscription.forbidden.id
  role         = "roles/pubsub.subscriber"
  member       = "serviceAccount:${google_service_account.listener.email}"
}
