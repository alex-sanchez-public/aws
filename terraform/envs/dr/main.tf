################################################################################
# terraform/envs/dr/main.tf
# DR environment – us-east-1 (passive standby)
################################################################################

###############################################################################
# Modules
###############################################################################

module "networking" {
  source = "../../modules/networking"

  environment        = var.environment
  aws_region         = var.aws_region
  vpc_cidr           = var.vpc_cidr
  cluster_name       = var.cluster_name
  az_count           = var.az_count
  single_nat_gateway = var.single_nat_gateway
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
  fargate_app_namespaces               = ["production", "external-secrets"]
  cluster_log_retention_days           = 30
}

# DR RDS: read replica of primary (created in primary region, not here)
# To promote: AWS RDS Console → modify read replica → promote to standalone
