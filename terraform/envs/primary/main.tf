################################################################################
# terraform/envs/primary/main.tf
# Root module – Primary region: us-west-2
################################################################################

###############################################################################
# Modules
###############################################################################

module "networking" {
  source = "../../modules/networking"

  environment  = var.environment
  aws_region   = var.aws_region
  vpc_cidr     = var.vpc_cidr
  cluster_name = var.cluster_name
  az_count     = var.az_count
}

module "eks" {
  source = "../../modules/eks"

  environment                          = var.environment
  cluster_name                         = var.cluster_name
  cluster_version                      = var.cluster_version
  cluster_admin_role_arn               = aws_iam_role.eks_cluster_admin.arn
  vpc_id                               = module.networking.vpc_id
  private_subnet_ids                   = module.networking.private_subnet_ids
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
}

module "rds" {
  source = "../../modules/rds"

  environment          = var.environment
  db_name              = var.db_name
  db_username          = var.db_username
  db_subnet_ids        = module.networking.db_subnet_ids
  private_subnet_cidrs = module.networking.private_subnet_cidrs
  vpc_id               = module.networking.vpc_id
}

module "secrets" {
  source = "../../modules/secrets"

  environment                  = var.environment
  secret_names                 = var.secret_names
  oidc_provider_arn            = module.eks.oidc_provider_arn
  oidc_provider_url            = module.eks.oidc_provider_url
  app_namespace                = var.app_namespace
  app_service_account_name     = var.app_service_account_name
  irsa_permission_boundary_arn = module.eks.irsa_permission_boundary_arn
}

module "s3" {
  source = "../../modules/s3"

  environment                  = var.environment
  bucket_configs               = var.bucket_configs
  oidc_provider_arn            = module.eks.oidc_provider_arn
  oidc_provider_url            = module.eks.oidc_provider_url
  app_namespace                = var.app_namespace
  app_service_account_name     = var.app_service_account_name
  irsa_permission_boundary_arn = module.eks.irsa_permission_boundary_arn
}

data "aws_caller_identity" "current" {}
