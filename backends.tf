terraform {
  backend "s3" {
    bucket       = "chukstech126-terraform-state-eu-north-1"
    key          = "terraform.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
    encrypt      = true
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