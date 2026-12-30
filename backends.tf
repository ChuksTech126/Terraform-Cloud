terraform {
  cloud {
    organization = "Chuks_Tech"

    workspaces {
      name = "preprod-cloud-migration"
    }
  }
  required_version = "~> 1.14"

  required_providers {
    aws = {
      version = "~> 6.1"
      source  = "hashicorp/aws"
    }
    random = {
      version = "~> 3.6"
      source  = "hashicorp/random"
    }
  }
}