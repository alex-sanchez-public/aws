variable "environment" {
  description = "Deployment environment name (e.g. primary, dr)."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,18}[a-z0-9]$", var.environment))
    error_message = "environment must be 3–20 lowercase alphanumeric/hyphen characters, starting with a letter."
  }
}

variable "aws_region" {
  description = "AWS region for the Terraform state backend resources."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.aws_region))
    error_message = "aws_region must be a valid AWS region identifier (e.g. us-west-2)."
  }
}

variable "kms_deletion_window_days" {
  description = "Number of days before the KMS key is permanently deleted after scheduling deletion."
  type        = number
  default     = 30

  validation {
    condition     = var.kms_deletion_window_days >= 7 && var.kms_deletion_window_days <= 30
    error_message = "kms_deletion_window_days must be between 7 and 30."
  }
}

variable "noncurrent_version_expiration_days" {
  description = "Days after which non-current object versions are permanently removed from the state bucket."
  type        = number
  default     = 90
}

variable "tags" {
  description = "Additional tags to merge into every resource created by this module."
  type        = map(string)
  default     = {}
}

variable "manage_ci_iam" {
  description = "Whether this bootstrap manages the account-unique GitHub Actions OIDC provider and CI roles."
  type        = bool
  default     = false
}

variable "github_repo" {
  description = "GitHub repository allowed to assume CI roles (format: owner/repo)."
  type        = string

  validation {
    condition     = can(regex("^[^/]+/[^/]+$", var.github_repo))
    error_message = "github_repo must be in owner/repo format."
  }
}
