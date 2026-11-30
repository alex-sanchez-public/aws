###############################################################################
# terraform/modules/rds/outputs.tf
###############################################################################

output "db_endpoint" {
  description = "Connection endpoint for the RDS instance (host:port). Use this as the PGHOST value for application configuration."
  value       = aws_db_instance.main.endpoint
}

output "db_port" {
  description = "Port the RDS instance listens on (always 5432 for PostgreSQL)."
  value       = aws_db_instance.main.port
}

output "db_secret_arn" {
  description = "ARN of the AWS Secrets Manager secret that holds the master user credentials. Retrieve via GetSecretValue; never stored in state."
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}

output "db_instance_id" {
  description = "RDS instance identifier. Use this as the resource ID in monitoring, CLI commands, and tagging."
  value       = aws_db_instance.main.id
}

output "db_instance_arn" {
  description = "ARN of the RDS DB instance."
  value       = aws_db_instance.main.arn
}

output "db_security_group_id" {
  description = "ID of the security group attached to the RDS instance. Reference this in application-tier security groups to restrict egress to only this group."
  value       = aws_security_group.rds.id
}

output "kms_key_arn" {
  description = "ARN of the KMS key used for RDS storage and master-user-secret encryption."
  value       = aws_kms_key.rds.arn
}

output "kms_key_id" {
  description = "ID of the KMS key used for RDS storage and master-user-secret encryption. Pass this to other modules that need to grant access to the same key."
  value       = aws_kms_key.rds.key_id
}
