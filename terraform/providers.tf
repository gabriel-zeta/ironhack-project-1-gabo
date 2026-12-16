# DONE FOR YOU: the providers, your handle and the tags. Do not remove the tags: verify-teardown.sh finds your resources by them.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws      = { source = "hashicorp/aws", version = "~> 6.0" }
    tls      = { source = "hashicorp/tls", version = "~> 4.0" }
    local    = { source = "hashicorp/local", version = "~> 2.5" }
    external = { source = "hashicorp/external", version = "~> 2.3" }
  }

  # Remote state in S3. The bucket (votingapp-tfstate-<handle>-<account id>, versioning on) is created
  # first by terraform/state-bucket, which also writes its name into backend.hcl.
  # Backend blocks cannot read variables, so the bucket name is passed at init time:
  #   terraform -chdir=terraform init -backend-config=backend.hcl
  backend "s3" {
    # Path of the state file inside the bucket
    key = "votingapp/terraform.tfstate"
    # Same region as variable "region" (a backend cannot read variables)
    region = "us-east-1"
    # Lock file next to the state in S3, so two applies can never run at the same time
    use_lockfile = true
    # Encrypt the state file at rest
    encrypt = true
  }
}

# Your handle (your IAM user name, shortened). The whole class shares one AWS account.
data "external" "me" {
  program = ["bash", "${path.module}/../.lab/handle.sh", "--json"]
}

locals {
  student = data.external.me.result.student
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "votingapp", student = local.student } # verify-teardown.sh finds YOUR resources by these two tags
  }
}
