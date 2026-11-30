output "cluster_name" {
  description = "Name of the EKS cluster."
  value       = aws_eks_cluster.this.name
}

output "cluster_endpoint" {
  description = "Endpoint URL for the EKS cluster API server."
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_ca_certificate" {
  description = "Base64-encoded certificate authority data for the cluster."
  value       = aws_eks_cluster.this.certificate_authority[0].data
  sensitive   = true
}

output "oidc_provider_arn" {
  description = "ARN of the OIDC provider for the cluster."
  value       = aws_iam_openid_connect_provider.this.arn
}

output "oidc_provider_url" {
  description = "URL of the OIDC provider (without https://) for use in IAM condition keys."
  value       = local.oidc_issuer_url
}

output "cluster_security_group_id" {
  description = "ID of the additional security group attached to the EKS control plane."
  value       = aws_security_group.cluster.id
}

output "fargate_pod_execution_role_arn" {
  description = "ARN of the IAM role used by Fargate pod execution."
  value       = aws_iam_role.fargate_pod_execution.arn
}

output "irsa_permission_boundary_arn" {
  description = "ARN of the IRSA permission boundary policy (applied to all pod IAM roles)."
  value       = aws_iam_policy.irsa_permission_boundary.arn
}
