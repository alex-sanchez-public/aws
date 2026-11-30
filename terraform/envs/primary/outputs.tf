###############################################################################
# terraform/envs/primary/outputs.tf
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

output "rds_endpoint" {
  description = "RDS instance endpoint"
  value       = module.rds.db_endpoint
  sensitive   = true
}

output "s3_bucket_names" {
  description = "S3 bucket names"
  value       = module.s3.bucket_names
}

output "external_secrets_irsa_role_arn" {
  description = "IRSA role ARN for External Secrets Operator"
  value       = module.secrets.irsa_role_arn
}

output "alb_controller_role_arn" {
  description = "IRSA role ARN for ALB Controller"
  value       = aws_iam_role.alb_controller.arn
}

output "rds_db_instance_arn" {
  description = "ARN of the RDS DB instance"
  value       = module.rds.db_instance_arn
}

output "app_irsa_role_arn" {
  description = "IRSA role ARN for application pods (secrets + RDS IAM auth)"
  value       = aws_iam_role.app.arn
}

output "github_actions_role_arn" {
  description = "IAM role ARN for GitHub Actions OIDC — use in aws-actions/configure-aws-credentials"
  value       = aws_iam_role.github_actions.arn
}
