################################################################################
# terraform/envs/dr/versions.tf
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
    bucket         = "tf-state-eks-primary-us-east-1-ACCOUNT_ID"
    key            = "primary/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tf-lock-eks-primary-us-east-1"
    encrypt        = true
  }
}
