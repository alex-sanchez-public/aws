# Enables point-in-time restore in DR after a regional failover. Failover steps
# will be documented in WP-10.
resource "aws_kms_key" "rds_backup_replication" {
  description         = "KMS key for DR cross-region RDS automated backup replication"
  enable_key_rotation = true
}

resource "aws_db_instance_automated_backups_replication" "primary" {
  source_db_instance_arn = var.primary_db_instance_arn
  kms_key_id             = aws_kms_key.rds_backup_replication.arn
  retention_period       = 7
}
