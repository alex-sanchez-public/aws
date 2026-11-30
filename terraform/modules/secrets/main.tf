# ─────────────────────────────────────────────────────────────────────────────
# terraform/modules/secrets/main.tf
# Secrets Manager secrets + KMS key + IRSA role for app-secrets-reader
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
# KMS key — encrypts every secret in this module
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_kms_key" "secrets" {
  description             = "${var.environment} secrets manager KMS key"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EnableRootAccountFullControl"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowSecretsManagerServiceUse"
        Effect = "Allow"
        Principal = {
          Service = "secretsmanager.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:ReEncrypt*",
          "kms:DescribeKey",
          "kms:CreateGrant"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:CallerAccount" = data.aws_caller_identity.current.account_id
            "kms:ViaService"    = "secretsmanager.${data.aws_region.current.name}.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = {
    Name        = "${var.environment}-secrets-kms"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_kms_alias" "secrets" {
  name          = "alias/${var.environment}-secrets"
  target_key_id = aws_kms_key.secrets.key_id
}

# ─────────────────────────────────────────────────────────────────────────────
# Secrets Manager secrets — one per entry in var.secret_names
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_secretsmanager_secret" "app" {
  for_each = toset(var.secret_names)

  name                    = "${var.environment}/${each.key}"
  description             = "Application secret: ${each.key} (${var.environment})"
  kms_key_id              = aws_kms_key.secrets.arn
  recovery_window_in_days = 7

  tags = {
    Name        = "${var.environment}/${each.key}"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_secretsmanager_secret_version" "app" {
  for_each = toset(var.secret_names)

  secret_id     = aws_secretsmanager_secret.app[each.key].id
  secret_string = jsonencode({ placeholder = "REPLACE_ME" })

  lifecycle {
    ignore_changes = [secret_string]
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# IRSA IAM role — app-secrets-reader
# ─────────────────────────────────────────────────────────────────────────────

# Strip the https:// prefix from the OIDC provider URL for the condition key.
locals {
  oidc_provider_id = replace(var.oidc_provider_url, "https://", "")
}

data "aws_iam_policy_document" "app_secrets_reader_trust" {
  statement {
    sid     = "AllowEKSOIDCAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:sub"
      values   = ["system:serviceaccount:${var.app_namespace}:${var.app_service_account_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app_secrets_reader" {
  name                 = "${var.environment}-app-secrets-reader"
  assume_role_policy   = data.aws_iam_policy_document.app_secrets_reader_trust.json
  permissions_boundary = var.irsa_permission_boundary_arn

  tags = {
    Name        = "${var.environment}-app-secrets-reader"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

data "aws_iam_policy_document" "app_secrets_reader_inline" {
  statement {
    sid    = "AllowReadSecrets"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
    ]
    resources = [for s in aws_secretsmanager_secret.app : s.arn]
  }

  statement {
    sid     = "AllowDecryptWithSecretsKMS"
    effect  = "Allow"
    actions = ["kms:Decrypt"]
    resources = [aws_kms_key.secrets.arn]
  }
}

resource "aws_iam_role_policy" "app_secrets_reader" {
  name   = "read-app-secrets"
  role   = aws_iam_role.app_secrets_reader.id
  policy = data.aws_iam_policy_document.app_secrets_reader_inline.json
}

# ─────────────────────────────────────────────────────────────────────────────
# IRSA role for External Secrets Operator — reads all managed secrets
# Separate from app-secrets-reader to limit blast radius per component.
# ─────────────────────────────────────────────────────────────────────────────

data "aws_iam_policy_document" "eso_trust" {
  statement {
    sid     = "AllowESOOIDCAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:sub"
      values   = ["system:serviceaccount:${var.eso_namespace}:${var.eso_service_account}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "eso" {
  name                 = "${var.environment}-external-secrets-operator"
  assume_role_policy   = data.aws_iam_policy_document.eso_trust.json
  permissions_boundary = var.irsa_permission_boundary_arn

  tags = {
    Name        = "${var.environment}-external-secrets-operator"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

data "aws_iam_policy_document" "eso_inline" {
  statement {
    sid    = "AllowReadSecrets"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
      "secretsmanager:ListSecretVersionIds",
    ]
    resources = [for s in aws_secretsmanager_secret.app : s.arn]
  }

  statement {
    sid       = "AllowDecryptWithSecretsKMS"
    effect    = "Allow"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.secrets.arn]
  }
}

resource "aws_iam_role_policy" "eso" {
  name   = "read-app-secrets"
  role   = aws_iam_role.eso.id
  policy = data.aws_iam_policy_document.eso_inline.json
}
