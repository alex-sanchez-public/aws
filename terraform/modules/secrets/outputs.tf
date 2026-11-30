output "secret_arns" {
  description = "Map of secret logical name to its AWS Secrets Manager ARN."
  value       = { for name, secret in aws_secretsmanager_secret.app : name => secret.arn }
}

output "kms_key_arn" {
  description = "ARN of the KMS key used to encrypt all secrets in this module."
  value       = aws_kms_key.secrets.arn
}

output "irsa_role_arn" {
  description = "ARN of the IAM role to annotate on the Kubernetes ServiceAccount for IRSA-based secret access."
  value       = aws_iam_role.app_secrets_reader.arn
}

output "eso_irsa_role_arn" {
  description = "ARN of the dedicated IRSA role for External Secrets Operator."
  value       = aws_iam_role.eso.arn
}
