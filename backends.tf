terraform {
  cloud {
    organization = "Chuks_Tech"

    workspaces {
      name = "preprod-Terraform-cloud"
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