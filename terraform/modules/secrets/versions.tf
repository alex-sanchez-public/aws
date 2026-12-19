###############################################################################
# terraform/modules/secrets/versions.tf
# Version and provider constraints
###############################################################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}
