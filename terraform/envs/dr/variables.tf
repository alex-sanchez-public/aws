###############################################################################
# terraform/envs/dr/variables.tf
###############################################################################

variable "environment" {
  description = "Deployment environment name"
  type        = string
}

variable "cluster_log_retention_days" {
  description = "Number of days to retain EKS control-plane logs."
  type        = number
  default     = 90
}
variable "project_name" {
  description = "Project identifier"
  type        = string
  default     = "eks-platform"
}

variable "aws_region" {
  description = "AWS region for DR deployment"
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.1.0.0/16"
}

variable "az_count" {
  description = "Number of availability zones"
  type        = number
  default     = 3
}

variable "single_nat_gateway" {
  description = "Use one NAT gateway shared across all Availability Zones."
  type        = bool
  default     = true
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.37"
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "CIDR blocks allowed to access cluster endpoint"
  type        = list(string)

  validation {
    condition     = length(var.cluster_endpoint_public_access_cidrs) > 0 && !contains(var.cluster_endpoint_public_access_cidrs, "0.0.0.0/0")
    error_message = "Provide at least one restricted CIDR; 0.0.0.0/0 is not allowed."
  }
}

variable "cluster_admin_principal_arns" {
  description = "IAM principal ARNs allowed to assume the cluster-admin role with MFA."
  type        = list(string)

  validation {
    condition     = length(var.cluster_admin_principal_arns) > 0 && alltrue([for arn in var.cluster_admin_principal_arns : !endswith(arn, ":root")])
    error_message = "Provide at least one IAM principal ARN, and do not include account root ARNs."
  }
}

variable "ci_role_arns" {
  description = "CI IAM role ARNs allowed to assume the cluster-admin role."
  type        = list(string)
  default     = []
}

variable "primary_db_instance_arn" {
  description = "ARN of the primary-region RDS instance whose automated backups are replicated to this region"
  type        = string
}
