terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    snowflake = {
      source  = "snowflakedb/snowflake"
      version = "~> 2.0"
    }
  }

  # Remote state in S3 (created by terraform/bootstrap).
  # use_lockfile = native S3 state locking, so two people/CI runs can't apply at once.
  # The bucket name contains the AWS account ID, so it is kept out of git:
  # terraform init -backend-config=backend.hcl (see backend.hcl.example).
  backend "s3" {
    key          = "main/terraform.tfstate"
    region       = "eu-central-1"
    profile      = "personal"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  default_tags {
    tags = {
      project    = "cdebite-capstone"
      managed_by = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
}
