# ─────────────────────────────────────────────────────────────────────────────
# terraform/modules/s3/main.tf
# Application S3 buckets with KMS encryption, versioning, lifecycle policies
# ─────────────────────────────────────────────────────────────────────────────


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
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action = [
          "kms:GenerateDataKey*",
          "kms:Decrypt"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:CallerAccount" = data.aws_caller_identity.current.account_id
            "kms:ViaService"    = "s3.${data.aws_region.current.name}.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = {
    BucketName = "${var.environment}-${each.key}-${data.aws_caller_identity.current.account_id}"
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
    BucketRole = each.key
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

    dynamic "transition" {
      for_each = each.value.intelligent_tiering ? [true] : []
      content {
        days          = 0
        storage_class = "INTELLIGENT_TIERING"
      }
    }

    dynamic "transition" {
      for_each = each.value.intelligent_tiering ? [] : [true]
      content {
        days          = each.value.lifecycle_ia_days
        storage_class = "STANDARD_IA"
      }
    }

    dynamic "transition" {
      for_each = each.value.intelligent_tiering ? [] : [true]
      content {
        days          = each.value.lifecycle_glacier_days
        storage_class = "GLACIER"
      }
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

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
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

data "aws_iam_policy_document" "app_s3_access" {
  statement {
    sid    = "BucketObjectAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:DeleteObjectVersion",
    ]
    resources = [
      for name, _ in var.bucket_configs :
      "arn:aws:s3:::${var.environment}-${name}-${data.aws_caller_identity.current.account_id}/*"
    ]
  }

  statement {
    sid       = "BucketListAccess"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [for name, _ in var.bucket_configs : "arn:aws:s3:::${var.environment}-${name}-${data.aws_caller_identity.current.account_id}"]
  }

  statement {
    sid    = "KMSDecryptEncrypt"
    effect = "Allow"
    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey*",
      "kms:Encrypt",
      "kms:DescribeKey",
      "kms:ReEncrypt*",
    ]
    resources = [for name, _ in var.bucket_configs : aws_kms_key.bucket[name].arn]
  }
}

resource "aws_iam_policy" "app_s3_access" {
  name        = "${var.environment}-app-s3-access"
  description = "Application access to the environment S3 buckets and their KMS keys."
  policy      = data.aws_iam_policy_document.app_s3_access.json
}
