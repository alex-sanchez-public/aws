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
  description = "HTTPS URL of the EKS cluster OIDC issuer (e.g. https://oidc.eks.us-west-2.amazonaws.com/id/EXAMPLE). Used to build the sub condition key."
  type        = string
}

variable "app_namespace" {
  description = "Kubernetes namespace of the workload that will assume the IRSA role."
  type        = string
  default     = "production"
}

variable "app_service_account_name" {
  description = "Kubernetes ServiceAccount name bound to the IRSA role via the sub condition."
  type        = string
  default     = "app"
}

variable "irsa_permission_boundary_arn" {
  description = "ARN of the IAM permission boundary policy for IRSA roles."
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
