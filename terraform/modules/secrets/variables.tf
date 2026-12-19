variable "environment" {
  description = "Deployment environment name (e.g. production, staging). Used as the secret name prefix."
  type        = string
}

variable "secret_names" {
  description = "List of logical secret names to create. Each secret is stored as <environment>/<name>."
  type        = list(string)
}

variable "oidc_provider_arn" {
  description = "ARN of the IAM OIDC identity provider for the EKS cluster (used in the IRSA trust policy)."
  type        = string
}

variable "oidc_provider_url" {
  description = "EKS cluster OIDC issuer URL without the https:// prefix, used to build the sub condition key."
  type        = string
}

variable "irsa_permission_boundary_arn" {
  description = "ARN of the IAM permission boundary policy for the External Secrets Operator role."
  type        = string
}


variable "eso_namespace" {
  description = "Kubernetes namespace where External Secrets Operator is deployed."
  type        = string
  default     = "external-secrets"
}

variable "eso_service_account" {
  description = "Kubernetes ServiceAccount name used by External Secrets Operator."
  type        = string
  default     = "external-secrets"
}
