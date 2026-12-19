locals {
  external_secrets_namespace       = "external-secrets"
  external_secrets_service_account = "external-secrets"
  external_secrets_secret_names    = toset([])
  app_namespace                    = "production"
}

module "alb_controller" {
  source = "../../modules/alb-controller"

  cluster_name             = var.cluster_name
  oidc_provider_arn        = module.eks.oidc_provider_arn
  oidc_provider_url        = module.eks.oidc_provider_url
  aws_region               = var.aws_region
  vpc_id                   = module.networking.vpc_id
  chart_version            = "3.8.0"
  replica_count            = 1
  permissions_boundary_arn = module.eks.irsa_permission_boundary_arn
}

moved {
  from = aws_iam_role.alb_controller
  to   = module.alb_controller.aws_iam_role.alb_controller
}

moved {
  from = aws_iam_policy.alb_controller
  to   = module.alb_controller.aws_iam_policy.alb_controller
}

moved {
  from = aws_iam_role_policy_attachment.alb_controller
  to   = module.alb_controller.aws_iam_role_policy_attachment.alb_controller
}

moved {
  from = helm_release.aws_load_balancer_controller
  to   = module.alb_controller.helm_release.aws_load_balancer_controller
}

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  namespace        = local.external_secrets_namespace
  version          = "3.0.0"
  create_namespace = true

  set {
    name  = "serviceAccount.name"
    value = local.external_secrets_service_account
  }

  depends_on = [module.eks]
}

resource "kubectl_manifest" "secret_store" {
  yaml_body = yamlencode({
    apiVersion = "external-secrets.io/v1beta1"
    kind       = "ClusterSecretStore"
    metadata = {
      name = "aws-secrets"
    }
    spec = {
      provider = {
        aws = {
          service = "SecretsManager"
          region  = var.aws_region
          auth = {
            jwt = {
              serviceAccountRef = {
                name      = local.external_secrets_service_account
                namespace = local.external_secrets_namespace
              }
            }
          }
        }
      }
    }
  })

  depends_on = [helm_release.external_secrets]
}

resource "kubectl_manifest" "jwt_secret" {
  for_each = local.external_secrets_secret_names

  yaml_body = yamlencode({
    apiVersion = "external-secrets.io/v1beta1"
    kind       = "ExternalSecret"
    metadata = {
      name      = each.key
      namespace = local.app_namespace
    }
    spec = {
      refreshInterval = "1h"
      secretStoreRef = {
        name = "aws-secrets"
        kind = "ClusterSecretStore"
      }
      target = {
        name           = each.key
        creationPolicy = "Owner"
        deletionPolicy = "Retain"
      }
      data = [
        {
          secretKey = "value"
          remoteRef = {
            key = "${var.environment}/${each.key}"
          }
        }
      ]
    }
  })

  depends_on = [kubectl_manifest.secret_store]
}
