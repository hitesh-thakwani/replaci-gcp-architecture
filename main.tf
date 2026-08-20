terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }
}

provider "google" {}

data "google_project" "current" {}

# ---------------------------------------------------------
# Cloud Storage
# ---------------------------------------------------------

resource "google_storage_bucket" "input" {
  name                        = "${data.google_project.current.project_id}-replaci-input"
  location                    = "US"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
}

resource "google_storage_bucket" "output" {
  name                        = "${data.google_project.current.project_id}-replaci-output"
  location                    = "US"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
}

# ---------------------------------------------------------
# Pub/Sub processing
# ---------------------------------------------------------

resource "google_pubsub_topic" "processing" {
  name = "replaci-image-processing"
}

resource "google_pubsub_topic" "dead_letter" {
  name = "replaci-image-processing-dlq"
}

resource "google_pubsub_subscription" "processing" {
  name  = "replaci-image-processing-sub"
  topic = google_pubsub_topic.processing.id

  ack_deadline_seconds = 60

  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "60s"
  }

  dead_letter_policy {
    dead_letter_topic     = google_pubsub_topic.dead_letter.id
    max_delivery_attempts = 10
  }
}

resource "google_pubsub_subscription" "dead_letter" {
  name  = "replaci-image-processing-dlq-sub"
  topic = google_pubsub_topic.dead_letter.id
}

# ---------------------------------------------------------
# GCS -> Pub/Sub event notification
# ---------------------------------------------------------

data "google_storage_project_service_account" "gcs" {}

resource "google_pubsub_topic_iam_member" "gcs_publisher" {
  topic  = google_pubsub_topic.processing.id
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:${data.google_storage_project_service_account.gcs.email_address}"
}

resource "google_storage_notification" "input_created" {
  bucket         = google_storage_bucket.input.name
  topic          = google_pubsub_topic.processing.id
  payload_format = "JSON_API_V1"

  event_types = [
    "OBJECT_FINALIZE"
  ]

  depends_on = [
    google_pubsub_topic_iam_member.gcs_publisher
  ]
}

# ---------------------------------------------------------
# Pub/Sub service-agent permissions for dead lettering
# ---------------------------------------------------------

resource "google_pubsub_topic_iam_member" "dlq_publisher" {
  topic  = google_pubsub_topic.dead_letter.id
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:service-${data.google_project.current.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
}

resource "google_pubsub_subscription_iam_member" "processing_subscriber" {
  subscription = google_pubsub_subscription.processing.name
  role         = "roles/pubsub.subscriber"
  member       = "serviceAccount:service-${data.google_project.current.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
}
