# Bonus: the state is stored in S3, not in a local terraform.tfstate file.
#
# - shared: the state is not tied to one laptop
# - locked: "use_lockfile" (Terraform 1.10+) writes a .tflock object next to the state,
#   so two "terraform apply" runs cannot change the infrastructure at the same time.
#   No DynamoDB table is needed any more.
# - encrypted, versioned and never public (see state-bucket/main.tf)
#
# The bucket is created beforehand by the separate project in state-bucket/.
terraform {
  backend "s3" {
    bucket       = "onpk-tfstate-37a32beeee22c911099922aa5d"
    key          = "onpk/terraform.tfstate"
    region       = "eu-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
