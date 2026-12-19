################################################################################
# terraform/envs/primary/iam-ci.tf
# GitHub Actions OIDC CI identity
################################################################################

###############################################################################
# GitHub Actions OIDC — keyless CI auth
###############################################################################

# GitHub's OIDC thumbprints — both included for safe rotation.
# AWS uses library CA trust for token.actions.githubusercontent.com (not thumbprint),
# but both are kept here for correctness and future-proofing.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1", # pre-2023
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd", # 2023+
  ]
}

locals {
  # Split "owner/repo" for trust policy — GitHub now appends numeric IDs to sub
  # claims (e.g. "repo:owner@12345/repo@67890:pull_request"), so we wildcard them.
  github_owner     = split("/", var.github_repo)[0]
  github_repo_name = split("/", var.github_repo)[1]
}

data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    sid     = "AllowGitHubOIDC"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    # Scope to this repo only — matches both sub claim formats:
    #   legacy:  repo:owner/repo:*
    #   current: repo:owner@<id>/repo@<id>:*  (GitHub appends numeric IDs)
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_repo}:*",
        "repo:${local.github_owner}@*/${local.github_repo_name}@*:*",
      ]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "github_actions" {
  name               = "github-actions"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json

  tags = {
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_iam_role_policy" "github_actions" {
  name = "github-actions-policy"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # -----------------------------------------------------------------------
      # Terraform state backend
      # -----------------------------------------------------------------------
      {
        Sid    = "TerraformStateS3"
        Effect = "Allow"
        Action = [
          "s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket",
        ]
        Resource = [
          "arn:aws:s3:::tf-state-primary-${var.aws_region}-*",
          "arn:aws:s3:::tf-state-primary-${var.aws_region}-*/*",
        ]
      },
      {
        Sid    = "TerraformStateLock"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem",
        ]
        Resource = "arn:aws:dynamodb:${var.aws_region}:${data.aws_caller_identity.current.account_id}:table/tf-lock-primary-${var.aws_region}"
      },
      {
        Sid      = "TerraformStateKMS"
        Effect   = "Allow"
        Action   = ["kms:GenerateDataKey", "kms:Decrypt", "kms:DescribeKey"]
        Resource = "*"
      },
      # -----------------------------------------------------------------------
      # Read-only access for terraform plan across all managed services
      # -----------------------------------------------------------------------
      {
        Sid    = "TerraformPlanRead"
        Effect = "Allow"
        Action = [
          # EKS
          "eks:Describe*", "eks:List*",
          # EC2 / VPC / networking
          "ec2:Describe*", "ec2:List*", "ec2:Get*",
          # RDS
          "rds:Describe*", "rds:List*",
          # Secrets Manager
          "secretsmanager:Describe*", "secretsmanager:List*", "secretsmanager:GetResourcePolicy",
          # S3
          "s3:GetBucketPolicy", "s3:GetBucketAcl", "s3:GetBucketVersioning",
          "s3:GetBucketPublicAccessBlock", "s3:GetEncryptionConfiguration",
          "s3:GetLifecycleConfiguration", "s3:GetBucketLogging",
          "s3:GetBucketRequestPayment", "s3:GetBucketWebsite",
          "s3:GetBucketCORS", "s3:GetBucketObjectLockConfiguration",
          "s3:ListAllMyBuckets", "s3:ListBucket",
          # IAM
          "iam:Get*", "iam:List*",
          # KMS
          "kms:Describe*", "kms:List*", "kms:Get*",
          # CloudWatch Logs
          "logs:Describe*", "logs:List*",
          # Helm / Kubernetes
          "eks:AccessKubernetesApi",
          # OIDC
          "iam:GetOpenIDConnectProvider",
        ]
        Resource = "*"
      },
      # -----------------------------------------------------------------------
      # ECR — push/pull for app images
      # -----------------------------------------------------------------------
      {
        Sid      = "ECRAuth"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "ECRPushPull"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:DescribeRepositories",
          "ecr:CreateRepository",
        ]
        Resource = "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/*"
      },
    ]
  })
}
