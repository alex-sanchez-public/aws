output "bucket_names" {
  description = "Map of logical bucket name → actual S3 bucket ID (name). Useful for constructing S3 URIs."
  value = {
    for name, bucket in aws_s3_bucket.this :
    name => bucket.id
  }
}

output "bucket_arns" {
  description = "Map of logical bucket name → S3 bucket ARN. Used when granting cross-account or additional IAM access."
  value = {
    for name, bucket in aws_s3_bucket.this :
    name => bucket.arn
  }
}

output "irsa_role_arn" {
  description = "ARN of the IAM role app-s3-access to annotate the Kubernetes service account with."
  value       = aws_iam_role.app_s3_access.arn
}

output "kms_key_arns" {
  description = "Map of logical bucket name → KMS key ARN for each bucket's encryption key."
  value = {
    for name, key in aws_kms_key.bucket :
    name => key.arn
  }
}
