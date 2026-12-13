# Bootstrap project: creates the S3 bucket that stores the state of ../ (the main project).
#
# It must be a separate project. The main project cannot create the bucket its own state
# lives in: that state would have to exist before the bucket does.
# This project keeps its own (tiny) state locally; it changes almost never.
#
#   cd terraform/state-bucket && terraform init && terraform apply
#   then put the "bucket" output into ../backend.tf
#
# The bucket survives "terraform destroy" of the main project on purpose.
# Remove it at the very end: empty it, then "terraform destroy" here.

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
  default_tags {
    tags = {
      Project   = "tasklist"
      ManagedBy = "terraform"
      Course    = "ONPK"
    }
  }
}

resource "aws_s3_bucket" "state" {
  # Bucket names are global across all AWS accounts; the prefix gets a random suffix.
  bucket_prefix = "onpk-tfstate-"
}

# Every write of the state is kept as a version: a broken state can be rolled back.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# The state holds resource details (IPs, IDs), so it is encrypted at rest...
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# ...and can never be made public, not even by mistake.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Old state versions are removed after 30 days so the bucket does not grow forever.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}

output "bucket" {
  description = "Put this name into ../backend.tf"
  value       = aws_s3_bucket.state.bucket
}
