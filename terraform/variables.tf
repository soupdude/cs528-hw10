variable "project_id" {
  description = "Existing GCP project (reused from earlier homework)."
  type        = string
}

variable "region" {
  description = "Region for the VMs, load balancer, Cloud SQL and the code bucket."
  type        = string
  default     = "us-central1"
}

variable "web_zones" {
  description = "Two different zones in var.region, one web-server VM in each."
  type        = list(string)
  default     = ["us-central1-b", "us-central1-c"]

  validation {
    condition     = length(var.web_zones) == 2 && var.web_zones[0] != var.web_zones[1]
    error_message = "Give exactly two different zones."
  }
}

variable "listener_zone" {
  description = "Zone of the Pub/Sub listener VM (also runs the http-client)."
  type        = string
  default     = "us-central1-a"
}

variable "data_bucket" {
  description = "Existing HW2 bucket with the generated files. Reused read-only; Terraform does not manage it."
  type        = string
}

variable "data_prefix" {
  description = "Folder of the HW2 files inside data_bucket."
  type        = string
  default     = "12k-files/"
}

variable "network" {
  description = "VPC network for the VMs (the project's default network)."
  type        = string
  default     = "default"
}

variable "machine_type" {
  type    = string
  default = "e2-micro"
}

variable "db_tier" {
  description = "Cloud SQL machine tier for the temporary HW10 instance."
  type        = string
  default     = "db-f1-micro"
}

variable "ssh_source_ranges" {
  description = "Who may SSH to the HW10 VMs (gcloud compute ssh from Cloud Shell or a laptop)."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
