# ─────────────────────────────────────────────────────────────────────────────
# terraform/modules/s3/main.tf
# Application S3 buckets with KMS encryption, versioning, lifecycle policies
# ─────────────────────────────────────────────────────────────────────────────

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# ─────────────────────────────────────────────────────────────────────────────
# KMS keys – one per bucket
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_kms_key" "bucket" {
  for_each = var.bucket_configs

  description             = "KMS key for S3 bucket ${var.environment}-${each.key}"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  multi_region            = false

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EnableRootAccess"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowS3ServiceUse"
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey*",
          "kms:Decrypt"
        ]
        Resource = "*"
      }
    ]
  })

  tags = {
    Environment = var.environment
    BucketName  = "${var.environment}-${each.key}-${data.aws_caller_identity.current.account_id}"
    ManagedBy   = "terraform"
  }
}

resource "aws_kms_alias" "bucket" {
  for_each = var.bucket_configs

  name          = "alias/${var.environment}-s3-${each.key}"
  target_key_id = aws_kms_key.bucket[each.key].key_id
}

# ─────────────────────────────────────────────────────────────────────────────
# S3 Buckets
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_s3_bucket" "this" {
  for_each = var.bucket_configs

  bucket        = "${var.environment}-${each.key}-${data.aws_caller_identity.current.account_id}"
  force_destroy = false

  tags = {
    Environment = var.environment
    BucketRole  = each.key
    ManagedBy   = "terraform"
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# Block all public access
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_s3_bucket_public_access_block" "this" {
  for_each = var.bucket_configs

  bucket = aws_s3_bucket.this[each.key].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ─────────────────────────────────────────────────────────────────────────────
# Server-side encryption with dedicated KMS keys
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = var.bucket_configs

  bucket = aws_s3_bucket.this[each.key].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.bucket[each.key].arn
    }
    bucket_key_enabled = true
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# Versioning
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_s3_bucket_versioning" "this" {
  for_each = var.bucket_configs

  bucket = aws_s3_bucket.this[each.key].id

  versioning_configuration {
    status = each.value.versioning ? "Enabled" : "Suspended"
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# Lifecycle rules
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  for_each = var.bucket_configs

  depends_on = [aws_s3_bucket_versioning.this]

  bucket = aws_s3_bucket.this[each.key].id

  rule {
    id     = "tiered-storage"
    status = "Enabled"

    filter {}

    transition {
      days          = each.value.lifecycle_ia_days
      storage_class = "STANDARD_IA"
    }

    transition {
      days          = each.value.lifecycle_glacier_days
      storage_class = "GLACIER"
    }

    noncurrent_version_transition {
      noncurrent_days = each.value.lifecycle_ia_days
      storage_class   = "STANDARD_IA"
    }

    noncurrent_version_transition {
      noncurrent_days = each.value.lifecycle_glacier_days
      storage_class   = "GLACIER"
    }

    noncurrent_version_expiration {
      noncurrent_days = each.value.lifecycle_glacier_days * 2
    }
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# Bucket policies – enforce HTTPS
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_s3_bucket_policy" "this" {
  for_each = var.bucket_configs

  depends_on = [aws_s3_bucket_public_access_block.this]

  bucket = aws_s3_bucket.this[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyNonHTTPS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.this[each.key].arn,
          "${aws_s3_bucket.this[each.key].arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

# ─────────────────────────────────────────────────────────────────────────────
# IRSA role – app-s3-access
# ─────────────────────────────────────────────────────────────────────────────

data "aws_iam_policy_document" "irsa_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:sub"
      values   = ["system:serviceaccount:${var.app_namespace}:${var.app_service_account_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app_s3_access" {
  name                 = "${var.environment}-app-s3-access"
  assume_role_policy   = data.aws_iam_policy_document.irsa_assume_role.json
  permissions_boundary = var.irsa_permission_boundary_arn

  tags = {
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

data "aws_iam_policy_document" "app_s3_access" {
  statement {
    sid    = "BucketObjectAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = [
      for name, _ in var.bucket_configs :
      "arn:aws:s3:::${var.environment}-${name}-${data.aws_caller_identity.current.account_id}/*"
    ]
  }

  statement {
    sid    = "BucketListAccess"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      for name, _ in var.bucket_configs :
      "arn:aws:s3:::${var.environment}-${name}-${data.aws_caller_identity.current.account_id}"
    ]
  }

  statement {
    sid    = "KMSDecryptEncrypt"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey*",
      "kms:Decrypt",
    ]
    resources = [
      for name, _ in var.bucket_configs :
      aws_kms_key.bucket[name].arn
    ]
  }
}

resource "aws_iam_role_policy" "app_s3_access" {
  name   = "${var.environment}-app-s3-access"
  role   = aws_iam_role.app_s3_access.id
  policy = data.aws_iam_policy_document.app_s3_access.json
}
