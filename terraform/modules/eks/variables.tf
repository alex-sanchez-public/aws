variable "cluster_name" {
  description = "Name of the EKS cluster."
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS cluster."
  type        = string

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.cluster_version))
    error_message = "The cluster version must use the 1.x format."
  }
}

variable "vpc_id" {
  description = "ID of the VPC where the cluster will be created."
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for the EKS cluster and Fargate profiles."
  type        = list(string)
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "List of CIDR blocks that may access the cluster public endpoint."
  type        = list(string)

  validation {
    condition     = length(var.cluster_endpoint_public_access_cidrs) > 0 && !contains(var.cluster_endpoint_public_access_cidrs, "0.0.0.0/0")
    error_message = "Provide at least one restricted CIDR; 0.0.0.0/0 is not allowed."
  }
}

variable "tags" {
  description = "Map of tags to apply to all resources."
  type        = map(string)
  default     = {}
}
variable "cluster_admin_role_arn" {
  description = "IAM role ARN granted cluster admin access via EKS access entries."
  type        = string
}

variable "environment" {
  description = "Deployment environment name (e.g. production, staging)."
  type        = string
}
variable "fargate_app_namespaces" {
  description = "Namespaces assigned to the application Fargate profile."
  type        = list(string)
}

variable "cluster_log_retention_days" {
  description = "Number of days to retain EKS control-plane logs."
  type        = number
  default     = 90
}
