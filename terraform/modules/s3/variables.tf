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
    intelligent_tiering    = optional(bool, false)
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

