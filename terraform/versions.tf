terraform {
  # 1.10+ is needed for S3 state locking without DynamoDB (bonus, see README).
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # Used only to find out your public IP address for the Security Group.
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
  }
}

provider "aws" {
  region = var.region

  # Every resource gets these tags, so you can find (and check you deleted) them in the console.
  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
      Course    = "ONPK"
    }
  }
}
