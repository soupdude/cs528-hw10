terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "= 8.12.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
  # State stays local (terraform.tfstate) and is git-ignored: it holds the DB password.
}

provider "google" {
  project = var.project_id
  region  = var.region
}
