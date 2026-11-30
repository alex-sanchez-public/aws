################################################################################
# networking/variables.tf
################################################################################

variable "environment" {
  description = "Deployment environment name (e.g. production, staging)."
  type        = string

  validation {
    condition     = length(var.environment) > 0 && length(var.environment) <= 32
    error_message = "environment must be between 1 and 32 characters."
  }
}

variable "aws_region" {
  description = "AWS region where resources are deployed."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.aws_region))
    error_message = "aws_region must be a valid AWS region identifier (e.g. us-west-2)."
  }
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the VPC. Must be /16–/22 to allow /20 subnets across 3 tiers × 3 AZs."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "cluster_name" {
  description = "EKS cluster name, used in subnet tags for Kubernetes/ALB subnet discovery."
  type        = string

  validation {
    condition     = length(var.cluster_name) > 0
    error_message = "cluster_name must not be empty."
  }
}

variable "az_count" {
  description = "Number of Availability Zones to use. Must be 2 or 3."
  type        = number
  default     = 3

  validation {
    condition     = contains([2, 3], var.az_count)
    error_message = "az_count must be 2 or 3."
  }
}

variable "flow_log_retention_days" {
  description = "CloudWatch log retention in days for VPC flow logs."
  type        = number
  default     = 90

  validation {
    condition = contains(
      [1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653],
      var.flow_log_retention_days
    )
    error_message = "flow_log_retention_days must be a valid CloudWatch Logs retention value."
  }
}

variable "flow_log_kms_key_arn" {
  description = "KMS key ARN used to encrypt the VPC flow log CloudWatch log group. Leave empty to use AWS-managed key."
  type        = string
  default     = null
}
