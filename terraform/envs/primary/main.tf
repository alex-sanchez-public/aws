###############################################################################
# terraform/envs/primary/main.tf
# Root module – Primary region: us-west-2
###############################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.31"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.13"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  backend "s3" {
    # TODO: fill in values from `terraform output` after running terraform/bootstrap
    bucket         = "tf-state-primary-us-west-2-<ACCOUNT_ID>"
    key            = "primary/terraform.tfstate"
    region         = "us-west-2"
    dynamodb_table = "tf-lock-primary-us-west-2"
    encrypt        = true
    kms_key_id     = "arn:aws:kms:us-west-2:<ACCOUNT_ID>:key/<KEY_ID>"
  }
}

###############################################################################
# Providers
###############################################################################

data "aws_caller_identity" "current" {}

locals {
  # Split "owner/repo" for trust policy — GitHub now appends numeric IDs to sub
  # claims (e.g. "repo:owner@12345/repo@67890:pull_request"), so we wildcard them.
  github_owner     = split("/", var.github_repo)[0]
  github_repo_name = split("/", var.github_repo)[1]
}

# Main provider — manages all infrastructure
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Environment = var.environment
      ManagedBy   = "terraform"
      Project     = var.project_name
    }
  }
}

# Kubernetes and Helm providers use exec to call `aws eks get-token` at apply
# time using ambient credentials — no token expiry, no hardcoded values.
provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_ca_certificate)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", var.aws_region, "--role-arn", aws_iam_role.eks_cluster_admin.arn]
  }
}

provider "helm" {
  kubernetes {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_ca_certificate)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", var.aws_region, "--role-arn", aws_iam_role.eks_cluster_admin.arn]
    }
  }
}

###############################################################################
# Modules
###############################################################################

###############################################################################
# EKS Cluster Admin Role (grants Terraform + operators cluster-admin access)
###############################################################################


resource "aws_iam_role" "eks_cluster_admin" {
  name        = "eks-cluster-admin"
  description = "Cluster-admin role for EKS; assumed by Terraform and human operators."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = {
    ManagedBy = "terraform"
  }
}

resource "aws_iam_role_policy" "eks_cluster_admin" {
  name = "eks-cluster-admin-policy"
  role = aws_iam_role.eks_cluster_admin.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["eks:DescribeCluster", "eks:ListClusters"]
      Resource = "*"
    }]
  })
}

module "networking" {
  source = "../../modules/networking"

  environment        = var.environment
  aws_region         = var.aws_region
  vpc_cidr           = var.vpc_cidr
  cluster_name       = var.cluster_name
  az_count           = var.az_count
}

module "eks" {
  source = "../../modules/eks"

  environment                        = var.environment
  cluster_name                       = var.cluster_name
  cluster_version                    = var.cluster_version
  cluster_admin_role_arn             = aws_iam_role.eks_cluster_admin.arn
  vpc_id                             = module.networking.vpc_id
  private_subnet_ids                 = module.networking.private_subnet_ids
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
}

module "rds" {
  source = "../../modules/rds"

  environment           = var.environment
  db_name              = var.db_name
  db_username          = var.db_username
  db_subnet_ids        = module.networking.db_subnet_ids
  private_subnet_cidrs = module.networking.private_subnet_cidrs
  vpc_id               = module.networking.vpc_id
}

module "secrets" {
  source = "../../modules/secrets"

  environment                      = var.environment
  secret_names                     = var.secret_names
  oidc_provider_arn                = module.eks.oidc_provider_arn
  oidc_provider_url                = module.eks.oidc_provider_url
  app_namespace                    = var.app_namespace
  app_service_account_name         = var.app_service_account_name
  irsa_permission_boundary_arn     = module.eks.irsa_permission_boundary_arn
}

module "s3" {
  source = "../../modules/s3"

  environment                      = var.environment
  bucket_configs                   = var.bucket_configs
  oidc_provider_arn                = module.eks.oidc_provider_arn
  oidc_provider_url                = module.eks.oidc_provider_url
  app_namespace                    = var.app_namespace
  app_service_account_name         = var.app_service_account_name
  irsa_permission_boundary_arn     = module.eks.irsa_permission_boundary_arn
}

###############################################################################
# ALB Controller – IRSA Role + Helm Release
###############################################################################

data "aws_iam_policy_document" "alb_controller_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.eks.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${module.eks.oidc_provider_url}:sub"
      values   = ["system:serviceaccount:kube-system:aws-load-balancer-controller"]
    }

    condition {
      test     = "StringEquals"
      variable = "${module.eks.oidc_provider_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "alb_controller" {
  name                 = "${var.cluster_name}-alb-controller"
  assume_role_policy   = data.aws_iam_policy_document.alb_controller_assume.json
  permissions_boundary = module.eks.irsa_permission_boundary_arn

  tags = {
    Name = "${var.cluster_name}-alb-controller"
  }
}

resource "aws_iam_policy" "alb_controller" {
  name        = "${var.cluster_name}-alb-controller-policy"
  description = "IAM policy for AWS Load Balancer Controller"
  policy      = file("${path.module}/alb-controller-policy.json")
}

resource "aws_iam_role_policy_attachment" "alb_controller" {
  role       = aws_iam_role.alb_controller.name
  policy_arn = aws_iam_policy.alb_controller.arn
}

resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  namespace  = "kube-system"
  version    = "1.8.1"

  set {
    name  = "clusterName"
    value = module.eks.cluster_name
  }

  set {
    name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
    value = aws_iam_role.alb_controller.arn
  }

  set {
    name  = "region"
    value = var.aws_region
  }

  set {
    name  = "vpcId"
    value = module.networking.vpc_id
  }

  depends_on = [
    module.eks,
    aws_iam_role_policy_attachment.alb_controller,
  ]
}

###############################################################################
# Helm: External Secrets Operator
###############################################################################

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  namespace        = var.external_secrets_namespace
  version          = "0.9.19"
  create_namespace = true

  set {
    name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
    value = module.secrets.eso_irsa_role_arn
  }

  set {
    name  = "serviceAccount.name"
    value = var.external_secrets_service_account
  }

  set {
    name  = "serviceAccount.create"
    value = "true"
  }

  depends_on = [
    module.eks,
    module.secrets,
  ]
}

###############################################################################
# External Secrets Kubernetes resources
###############################################################################

# SecretStore — tells ESO how to reach AWS Secrets Manager
resource "kubernetes_manifest" "secret_store" {
  manifest = {
    apiVersion = "external-secrets.io/v1beta1"
    kind       = "SecretStore"
    metadata = {
      name      = "aws-secrets"
      namespace = var.external_secrets_namespace
    }
    spec = {
      provider = {
        aws = {
          service = "SecretsManager"
          region  = var.aws_region
          auth = {
            jwt = {
              serviceAccountRef = {
                name = var.external_secrets_service_account
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.external_secrets]
}

# ExternalSecret — syncs primary/jwt-secret from Secrets Manager into K8s
resource "kubernetes_manifest" "jwt_secret" {
  manifest = {
    apiVersion = "external-secrets.io/v1beta1"
    kind       = "ExternalSecret"
    metadata = {
      name      = "jwt-secret"
      namespace = var.external_secrets_namespace
    }
    spec = {
      refreshInterval = "1h"
      secretStoreRef = {
        name = kubernetes_manifest.secret_store.manifest.metadata.name
        kind = "SecretStore"
      }
      target = {
        name             = "jwt-secret"
        creationPolicy   = "Owner"
        deletionPolicy   = "Retain"
      }
      data = [
        {
          secretKey = "value"
          remoteRef = {
            key = "primary/jwt-secret"
          }
        }
      ]
    }
  }

  depends_on = [kubernetes_manifest.secret_store]
}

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

  tags = {
    Environment = var.environment
    ManagedBy   = "terraform"
  }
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
        Resource = ["arn:aws:rds:${var.aws_region}:${data.aws_caller_identity.current.account_id}:db:*"]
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
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",  # 2023+
  ]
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
      values   = [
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
        Sid    = "ECRAuth"
        Effect = "Allow"
        Action = ["ecr:GetAuthorizationToken"]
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
