locals {
  ci_state_bucket_arn = "arn:aws:s3:::tf-state-*-${data.aws_caller_identity.current.account_id}"
  ci_state_key_arn    = "${local.ci_state_bucket_arn}/*"
  ci_lock_table_arn   = "arn:aws:dynamodb:${var.aws_region}:${data.aws_caller_identity.current.account_id}:table/tf-lock-*"
  ci_state_kms_arn    = aws_kms_key.state.arn
  ci_github_oidc_arn  = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.manage_ci_iam ? 1 : 0

  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}

import {
  for_each = var.manage_ci_iam ? toset(["github"]) : toset([])
  to       = aws_iam_openid_connect_provider.github[0]
  id       = local.ci_github_oidc_arn
}

data "aws_iam_policy_document" "github_actions_plan_trust" {
  count = var.manage_ci_iam ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repo}:pull_request"]
    }
  }
}

data "aws_iam_policy_document" "github_actions_apply_trust" {
  count = var.manage_ci_iam ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repo}:environment:production"]
    }
  }
}

resource "aws_iam_role" "github_actions_plan" {
  count              = var.manage_ci_iam ? 1 : 0
  name               = "github-actions-plan"
  assume_role_policy = data.aws_iam_policy_document.github_actions_plan_trust[0].json
}

resource "aws_iam_role_policy" "github_actions_plan" {
  count = var.manage_ci_iam ? 1 : 0
  name  = "github-actions-plan-policy"
  role  = aws_iam_role.github_actions_plan[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "TerraformPlanRead"
        Effect = "Allow"
        Action = [
          "eks:Describe*", "eks:List*", "ec2:Describe*", "ec2:List*", "ec2:Get*",
          "rds:Describe*", "rds:List*", "secretsmanager:Describe*", "secretsmanager:List*",
          "secretsmanager:GetResourcePolicy", "s3:GetBucketPolicy", "s3:GetBucketAcl",
          "s3:GetBucketVersioning", "s3:GetBucketPublicAccessBlock", "s3:GetEncryptionConfiguration",
          "s3:GetLifecycleConfiguration", "s3:GetBucketLogging", "s3:GetBucketRequestPayment",
          "s3:GetBucketWebsite", "s3:GetBucketCORS", "s3:GetBucketObjectLockConfiguration",
          "s3:ListAllMyBuckets", "s3:ListBucket", "iam:Get*", "iam:List*", "kms:Describe*",
          "kms:List*", "kms:Get*", "logs:Describe*", "logs:List*", "eks:AccessKubernetesApi",
          "iam:GetOpenIDConnectProvider"
        ]
        Resource = "*"
      },
      {
        Sid      = "TerraformStateRead"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:ListBucket"]
        Resource = [local.ci_state_bucket_arn, local.ci_state_key_arn]
      },
      {
        Sid      = "TerraformStateLock"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem"]
        Resource = local.ci_lock_table_arn
      },
      {
        Sid      = "TerraformStateKMS"
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:DescribeKey", "kms:GenerateDataKey"]
        Resource = local.ci_state_kms_arn
      },
      {
        Sid      = "ClusterAdminAssumeRole"
        Effect   = "Allow"
        Action   = ["sts:AssumeRole"]
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/*-cluster-admin"
      }
    ]
  })
}

resource "aws_iam_role" "github_actions_apply" {
  count              = var.manage_ci_iam ? 1 : 0
  name               = "github-actions-apply"
  assume_role_policy = data.aws_iam_policy_document.github_actions_apply_trust[0].json
}

resource "aws_iam_role_policy_attachment" "github_actions_apply_power_user" {
  count      = var.manage_ci_iam ? 1 : 0
  role       = aws_iam_role.github_actions_apply[0].name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

resource "aws_iam_role_policy" "github_actions_apply" {
  count = var.manage_ci_iam ? 1 : 0
  name  = "github-actions-apply-policy"
  role  = aws_iam_role.github_actions_apply[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "TerraformIamManagement"
        Effect = "Allow"
        Action = ["iam:*"]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/*"
        ]
      },
      { Sid = "CreateServiceLinkedRole", Effect = "Allow", Action = ["iam:CreateServiceLinkedRole"], Resource = "*" },
      {
        Sid      = "DenyCiRoleChanges"
        Effect   = "Deny"
        Action   = ["iam:*"]
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-*"
      },
      {
        Sid      = "DenyGithubOidcChanges"
        Effect   = "Deny"
        Action   = ["iam:*"]
        Resource = local.ci_github_oidc_arn
      },
      {
        Sid      = "TerraformState"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = local.ci_state_key_arn
      },
      {
        Sid      = "TerraformStateBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = local.ci_state_bucket_arn
      },
      {
        Sid      = "TerraformStateLock"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem"]
        Resource = local.ci_lock_table_arn
      },
      {
        Sid      = "TerraformStateKMS"
        Effect   = "Allow"
        Action   = ["kms:GenerateDataKey", "kms:Decrypt", "kms:DescribeKey"]
        Resource = local.ci_state_kms_arn
      },
      {
        Sid      = "ClusterAdminAssumeRole"
        Effect   = "Allow"
        Action   = ["sts:AssumeRole"]
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/*-cluster-admin"
      },
      {
        Sid      = "ECRAuth"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "ECRPush"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage",
          "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload",
          "ecr:PutImage", "ecr:DescribeRepositories"
        ]
        Resource = "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${var.environment}-*"
      }
    ]
  })
}
