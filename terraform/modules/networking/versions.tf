###############################################################################
# terraform/modules/networking/versions.tf
# Version and provider constraints
###############################################################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.56, < 6.0"
    }
  }
  required_version = ">= 1.7.0"
}
