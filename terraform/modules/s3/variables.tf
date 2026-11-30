variable "environment" {
  description = "Deployment environment name (e.g. primary, dr). Used as a prefix in all resource names."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,30}$", var.environment))
    error_message = "environment must be lowercase alphanumeric with hyphens, start with a letter, and be ≤31 characters."
  }
}

variable "bucket_configs" {
  description = <<-EOT
    Map of logical bucket names to configuration objects.
    - versioning:            Whether S3 versioning is enabled.
    - lifecycle_ia_days:     Days before transitioning objects to STANDARD_IA storage class.
    - lifecycle_glacier_days: Days before transitioning objects to GLACIER storage class.
      Must be greater than lifecycle_ia_days.
  EOT
  type = map(object({
    versioning             = bool
    lifecycle_ia_days      = number
    lifecycle_glacier_days = number
  }))

  validation {
    condition = alltrue([
      for name, cfg in var.bucket_configs :
      cfg.lifecycle_glacier_days > cfg.lifecycle_ia_days
    ])
    error_message = "lifecycle_glacier_days must be greater than lifecycle_ia_days for every bucket."
  }

  validation {
    condition = alltrue([
      for name, cfg in var.bucket_configs :
      cfg.lifecycle_ia_days >= 30
    ])
    error_message = "lifecycle_ia_days must be at least 30 (S3 minimum for STANDARD_IA)."
  }
}

variable "oidc_provider_arn" {
  description = "ARN of the EKS cluster OIDC provider for IRSA trust relationships."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:oidc-provider/", var.oidc_provider_arn))
    error_message = "oidc_provider_arn must be a valid IAM OIDC provider ARN."
  }
}

variable "oidc_provider_url" {
  description = "URL of the EKS OIDC provider without the https:// scheme (used as the IAM condition key prefix)."
  type        = string

  validation {
    condition     = can(regex("^oidc\\.eks\\.[a-z0-9-]+\\.amazonaws\\.com/id/[A-Z0-9]+$", var.oidc_provider_url))
    error_message = "oidc_provider_url must be in the form oidc.eks.<region>.amazonaws.com/id/<HASH> (no https://)."
  }
}

variable "app_namespace" {
  description = "Kubernetes namespace of the application service account that will assume the IRSA role."
  type        = string
  default     = "default"
}

variable "app_service_account_name" {
  description = "Kubernetes service account name that will assume the IRSA role for S3 access."
  type        = string
}

variable "irsa_permission_boundary_arn" {
  description = "ARN of the IAM permission boundary policy for IRSA roles."
  type        = string
}
