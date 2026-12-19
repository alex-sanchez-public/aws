###############################################################################
# terraform/envs/dr/outputs.tf
###############################################################################

output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint"
  value       = module.eks.cluster_endpoint
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.networking.vpc_id
}

output "note" {
  description = "DR environment note"
  value       = "RDS read replica should be promoted to primary during failover. See README.md."
}

output "eks_cluster_admin_role_arn" {
  description = "IAM role ARN for the EKS cluster-admin role"
  value       = aws_iam_role.eks_cluster_admin.arn
}
