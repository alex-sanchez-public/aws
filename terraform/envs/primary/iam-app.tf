################################################################################
# terraform/envs/primary/iam-app.tf
# App IRSA role, namespace and service account
################################################################################

###############################################################################
# App IRSA role — direct secrets access + RDS IAM authentication
# Used by application pods. ESO uses its own separate role.
###############################################################################

locals {
  oidc_provider_id = replace(module.eks.oidc_provider_url, "https://", "")
}

data "aws_iam_policy_document" "app_trust" {
  statement {
    sid     = "AllowEKSOIDCAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.eks.oidc_provider_arn]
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

resource "aws_iam_role" "app" {
  name                 = "${var.environment}-app"
  assume_role_policy   = data.aws_iam_policy_document.app_trust.json
  permissions_boundary = module.eks.irsa_permission_boundary_arn

}

resource "aws_iam_role_policy" "app" {
  name = "${var.environment}-app-policy"
  role = aws_iam_role.app.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadSecrets"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret",
        ]
        Resource = values(module.secrets.secret_arns)
      },
      {
        Sid      = "DecryptSecretsKMS"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [module.secrets.kms_key_arn]
      },
      {
        Sid    = "DescribeRDSInstance"
        Effect = "Allow"
        Action = [
          "rds:DescribeDBInstances",
        ]
        Resource = [module.rds.db_instance_arn]
      },
      {
        Sid    = "RDSIAMAuth"
        Effect = "Allow"
        Action = ["rds-db:connect"]
        Resource = [
          "arn:aws:rds-db:${var.aws_region}:${data.aws_caller_identity.current.account_id}:dbuser/${module.rds.db_instance_id}/${var.db_username}"
        ]
      },
    ]
  })
}
resource "aws_iam_role_policy_attachment" "app_s3" {
  role       = aws_iam_role.app.name
  policy_arn = module.s3.app_access_policy_arn
}

###############################################################################
# Application namespace + Service Account
###############################################################################

resource "kubernetes_namespace" "app" {
  metadata {
    name = var.app_namespace
    labels = {
      environment = var.environment
    }
  }

  depends_on = [module.eks]
}


resource "kubernetes_service_account" "app" {
  metadata {
    name      = var.app_service_account_name
    namespace = var.app_namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.app.arn
    }
  }

  depends_on = [module.eks, kubernetes_namespace.app]
}
