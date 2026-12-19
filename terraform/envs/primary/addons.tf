################################################################################
# terraform/envs/primary/addons.tf
# Cluster add-ons: ALB controller, External Secrets Operator
################################################################################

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
        name           = "jwt-secret"
        creationPolicy = "Owner"
        deletionPolicy = "Retain"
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
