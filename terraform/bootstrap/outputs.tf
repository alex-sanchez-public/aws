output "bucket_name" {
  description = "Name of the S3 bucket used for Terraform remote state storage."
  value       = aws_s3_bucket.state.id
}

output "bucket_arn" {
  description = "ARN of the S3 state bucket."
  value       = aws_s3_bucket.state.arn
}

output "table_name" {
  description = "Name of the DynamoDB table used for Terraform state locking."
  value       = aws_dynamodb_table.lock.name
}

output "table_arn" {
  description = "ARN of the DynamoDB lock table."
  value       = aws_dynamodb_table.lock.arn
}

output "kms_key_arn" {
  description = "ARN of the KMS key encrypting state bucket objects and the DynamoDB table."
  value       = aws_kms_key.state.arn
}

output "kms_key_id" {
  description = "ID of the KMS key encrypting state bucket objects and the DynamoDB table."
  value       = aws_kms_key.state.key_id
}

output "github_actions_plan_role_arn" {
  description = "ARN of the GitHub Actions plan role."
  value       = one(aws_iam_role.github_actions_plan[*].arn)
}

output "github_actions_apply_role_arn" {
  description = "ARN of the GitHub Actions apply role."
  value       = one(aws_iam_role.github_actions_apply[*].arn)
}
