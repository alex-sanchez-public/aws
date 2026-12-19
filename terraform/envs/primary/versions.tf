################################################################################
# terraform/envs/primary/versions.tf
# Version and provider constraints
################################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.31"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.13"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  backend "s3" {
    # TODO: fill in values from `terraform output` after running terraform/bootstrap
    bucket         = "tf-state-primary-us-west-2-<ACCOUNT_ID>"
    key            = "primary/terraform.tfstate"
    region         = "us-west-2"
    dynamodb_table = "tf-lock-primary-us-west-2"
    encrypt        = true
    kms_key_id     = "arn:aws:kms:us-west-2:<ACCOUNT_ID>:key/<KEY_ID>"
  }
}
