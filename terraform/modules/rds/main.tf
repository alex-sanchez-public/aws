###############################################################################
# terraform/modules/rds/main.tf
# Production PostgreSQL 16 RDS module
###############################################################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
  required_version = ">= 1.5"
}

###############################################################################
# KMS key — dedicated to this RDS instance
###############################################################################

resource "aws_kms_key" "rds" {
  description             = "${var.environment}-rds-postgres"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  tags = {
    Name        = "${var.environment}-rds-postgres"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_kms_alias" "rds" {
  name          = "alias/${var.environment}-rds-postgres"
  target_key_id = aws_kms_key.rds.key_id
}

###############################################################################
# Enhanced Monitoring IAM role
###############################################################################

data "aws_iam_policy_document" "rds_monitoring_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["monitoring.rds.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "rds_enhanced_monitoring" {
  name               = "${var.environment}-rds-enhanced-monitoring"
  assume_role_policy = data.aws_iam_policy_document.rds_monitoring_assume.json

  tags = {
    Name        = "${var.environment}-rds-enhanced-monitoring"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_iam_role_policy_attachment" "rds_enhanced_monitoring" {
  role       = aws_iam_role.rds_enhanced_monitoring.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

###############################################################################
# DB subnet group
###############################################################################

resource "aws_db_subnet_group" "main" {
  name        = "${var.environment}-postgres"
  description = "Subnet group for ${var.environment} PostgreSQL instance"
  subnet_ids  = var.db_subnet_ids

  tags = {
    Name        = "${var.environment}-postgres"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

###############################################################################
# Security group — ingress 5432 per CIDR, no egress rules
###############################################################################

resource "aws_security_group" "rds" {
  name        = "${var.environment}-rds-postgres"
  description = "Controls access to ${var.environment} PostgreSQL RDS instance"
  vpc_id      = var.vpc_id

  tags = {
    Name        = "${var.environment}-rds-postgres"
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "postgres" {
  for_each = toset(var.private_subnet_cidrs)

  security_group_id = aws_security_group.rds.id
  description       = "PostgreSQL access from ${each.key}"
  from_port         = 5432
  to_port           = 5432
  ip_protocol       = "tcp"
  cidr_ipv4         = each.key

  tags = {
    Name        = "${var.environment}-rds-postgres-ingress-${replace(each.key, "/", "-")}"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

###############################################################################
# RDS PostgreSQL instance
###############################################################################

resource "aws_db_instance" "main" {
  identifier = "${var.environment}-postgres"

  # Engine
  engine         = "postgres"
  engine_version = "16"

  # Instance sizing
  instance_class        = "db.t4g.micro"
  allocated_storage     = 20
  max_allocated_storage = 100
  storage_type          = "gp3"

  # Encryption
  storage_encrypted = true
  kms_key_id        = aws_kms_key.rds.arn

  # Credentials — AWS-managed secret in Secrets Manager
  manage_master_user_password   = true
  master_user_secret_kms_key_id = aws_kms_key.rds.arn
  username                      = var.db_username
  db_name                       = var.db_name

  # Networking
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false
  multi_az               = true

  # Backup
  backup_retention_period   = 7
  backup_window             = "03:00-04:00"
  maintenance_window        = "mon:04:00-mon:05:00"
  copy_tags_to_snapshot     = true
  delete_automated_backups  = false

  # Snapshots & protection
  deletion_protection       = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${var.environment}-postgres-final"

  # Monitoring — performance_insights not available on db.t4g.micro
  performance_insights_enabled = false
  monitoring_interval          = 60
  monitoring_role_arn          = aws_iam_role.rds_enhanced_monitoring.arn

  # IAM authentication — allows IRSA-based pods to connect without static passwords.
  # Tokens are short-lived (15 min). Password auth remains active on the master user;
  # create a separate rds_iam-granted DB user for app connections.
  iam_database_authentication_enabled = true

  # Other
  auto_minor_version_upgrade  = true
  apply_immediately           = false
  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]

  tags = {
    Name        = "${var.environment}-postgres"
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  depends_on = [aws_iam_role_policy_attachment.rds_enhanced_monitoring]
}
