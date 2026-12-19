# ─── Bootstrap: Terraform remote-state backend ────────────────────────────────
# Creates, per region:
#   • A KMS CMK (annual key rotation enabled)
#   • An S3 bucket (SSE-KMS, versioning, all public access blocked,
#                   TLS-only + encryption-enforcing bucket policy,
#                   lifecycle rules for version cleanup)
#   • A DynamoDB table for state locking (PAY_PER_REQUEST, SSE-KMS,
#                                        PITR enabled, deletion protection)
#
# Run once per region BEFORE initialising any environment module.
# After apply, configure the env module backend blocks with the outputs.
# ─────────────────────────────────────────────────────────────────────────────

terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.56, < 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = merge(
      {
        ManagedBy   = "terraform-bootstrap"
        Environment = var.environment
        Region      = var.aws_region
      },
      var.tags,
    )
  }
}

# ─── Data ─────────────────────────────────────────────────────────────────────

data "aws_caller_identity" "current" {}

# ─── Locals ───────────────────────────────────────────────────────────────────

locals {
  # Bucket names are globally unique; include account ID to prevent collisions
  # across AWS accounts and avoid name-squatting risks.
  bucket_name = "tf-state-${var.environment}-${var.aws_region}-${data.aws_caller_identity.current.account_id}"
  table_name  = "tf-lock-${var.environment}-${var.aws_region}"
}

# ─── KMS customer-managed key ─────────────────────────────────────────────────

resource "aws_kms_key" "state" {
  description             = "Terraform state backend – ${var.environment}/${var.aws_region}"
  enable_key_rotation     = true
  deletion_window_in_days = var.kms_deletion_window_days

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "tf-state-key-policy"
    Statement = [
      {
        # Root account retains full administrative access; never lock yourself out.
        Sid    = "EnableRootAccountFullAccess"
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
          "kms:GenerateDataKey",
          "kms:Decrypt",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:CallerAccount" = data.aws_caller_identity.current.account_id
            "kms:ViaService"    = "s3.${var.aws_region}.amazonaws.com"
          }
        }
      },
      {
        Sid    = "AllowDynamoDBServiceUse"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:DescribeKey",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:CallerAccount" = data.aws_caller_identity.current.account_id
            "kms:ViaService"    = "dynamodb.${var.aws_region}.amazonaws.com"
          }
        }
      },
    ]
  })
}

resource "aws_kms_alias" "state" {
  name          = "alias/tf-state-${var.environment}-${var.aws_region}"
  target_key_id = aws_kms_key.state.key_id
}

# ─── S3 state bucket ──────────────────────────────────────────────────────────

resource "aws_s3_bucket" "state" {
  bucket        = local.bucket_name
  force_destroy = false

  tags = {
    Name = local.bucket_name
  }
}

# Block every avenue for public access — all four flags required.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Versioning is mandatory: state recovery and lock correctness depend on it.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }

  # Public-access block must be in place before enabling versioning.
  depends_on = [aws_s3_bucket_public_access_block.state]
}

# SSE-KMS with Bucket Key — reduces KMS API call volume and cost.
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    bucket_key_enabled = true

    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.state.arn
    }
  }

  depends_on = [aws_s3_bucket_public_access_block.state]
}

# Bucket policy: enforce TLS in transit and KMS encryption on every PUT.
resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyNonTLSRequests"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.state.arn,
          "${aws_s3_bucket.state.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
      {
        Sid       = "DenyUnencryptedObjectUploads"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.state.arn}/*"
        Condition = {
          StringNotEquals = {
            "s3:x-amz-server-side-encryption" = "aws:kms"
          }
        }
      },
      {
        Sid       = "DenyWrongKMSKey"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.state.arn}/*"
        Condition = {
          StringNotEquals = {
            "s3:x-amz-server-side-encryption-aws-kms-key-id" = aws_kms_key.state.arn
          }
        }
      },
    ]
  })

  # Must come after the public-access block to avoid a race condition where
  # S3 rejects the policy write before the block is fully in effect.
  depends_on = [aws_s3_bucket_public_access_block.state]
}

# Lifecycle: control cost from accumulated non-current versions.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  # Abort stale multipart uploads that were never completed.
  rule {
    id     = "abort-incomplete-multipart"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # Expire old non-current versions after the configured retention window.
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_expiration_days
    }

    # Remove residual delete markers once all versions beneath them are gone.
    expiration {
      expired_object_delete_marker = true
    }
  }

  # Versioning must be enabled before lifecycle rules referencing versions apply.
  depends_on = [aws_s3_bucket_versioning.state]
}

# ─── DynamoDB lock table ───────────────────────────────────────────────────────

resource "aws_dynamodb_table" "lock" {
  name         = local.table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  # Encrypt at rest with the same CMK as the state bucket.
  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.state.arn
  }

  # Prevent accidental table destruction; must be explicitly disabled before destroy.
  deletion_protection_enabled = true

  # Point-in-time recovery provides an additional safety net.
  point_in_time_recovery {
    enabled = true
  }

  tags = {
    Name = local.table_name
  }
}
