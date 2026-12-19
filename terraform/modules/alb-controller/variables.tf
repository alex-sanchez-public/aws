variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the cluster OIDC provider"
  type        = string
}

variable "oidc_provider_url" {
  description = "URL of the cluster OIDC provider without https://"
  type        = string
}

variable "aws_region" {
  description = "AWS region containing the cluster"
  type        = string
}

variable "vpc_id" {
  description = "VPC containing the cluster"
  type        = string
}

variable "chart_version" {
  description = "AWS Load Balancer Controller Helm chart version"
  type        = string
}

variable "replica_count" {
  description = "Number of controller replicas"
  type        = number
  default     = 2
}

variable "permissions_boundary_arn" {
  description = "Required IAM permissions boundary ARN for the controller role"
  type        = string
}
