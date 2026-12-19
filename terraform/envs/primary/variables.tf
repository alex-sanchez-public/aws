###############################################################################
# terraform/envs/primary/variables.tf
###############################################################################

variable "environment" {
  description = "Deployment environment name"
  type        = string
}

variable "project_name" {
  description = "Project identifier"
  type        = string
  default     = "eks-platform"
}

variable "aws_region" {
  description = "AWS region for primary deployment"
  type        = string
  default     = "us-west-2"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "az_count" {
  description = "Number of availability zones"
  type        = number
  default     = 3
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


variable "cluster_log_retention_days" {
  description = "Number of days to retain EKS control-plane logs."
  type        = number
  default     = 90
}

variable "db_name" {
  description = "RDS database name"
  type        = string
}

variable "db_username" {
  description = "RDS master username"
  type        = string
}

variable "secret_names" {
  description = "List of Secrets Manager secret paths"
  type        = list(string)

  validation {
    condition     = length(var.secret_names) > 0
    error_message = "secret_names must contain at least one secret name."
  }
}

variable "app_namespace" {
  description = "Kubernetes namespace for app workloads"
  type        = string
  default     = "production"

  validation {
    condition     = var.app_namespace != "default" && !startswith(var.app_namespace, "kube-")
    error_message = "app_namespace must not be default or start with kube-."
  }
}

variable "app_service_account_name" {
  description = "Kubernetes service account name"
  type        = string
  default     = "app"
}

variable "external_secrets_namespace" {
  description = "Kubernetes namespace for External Secrets Operator"
  type        = string
  default     = "external-secrets"
}

variable "external_secrets_service_account" {
  description = "Service account for External Secrets Operator"
  type        = string
  default     = "external-secrets"
}

variable "bucket_configs" {
  description = "S3 bucket configurations"
  type = map(object({
    versioning             = bool
    lifecycle_ia_days      = number
    lifecycle_glacier_days = number
    intelligent_tiering    = optional(bool, false)
  }))

  validation {
    condition     = length(var.bucket_configs) > 0
    error_message = "bucket_configs must contain at least one bucket configuration."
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
