################################################################################
# terraform/envs/primary/iam-admin.tf
# Cluster-admin role (Terraform + human operators)
################################################################################

###############################################################################
# EKS Cluster Admin Role (grants Terraform + operators cluster-admin access)
###############################################################################


resource "aws_iam_role" "eks_cluster_admin" {
  name        = "${var.cluster_name}-cluster-admin"
  description = "Cluster-admin role for EKS; assumed by Terraform and human operators."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{
        Effect    = "Allow"
        Principal = { AWS = var.cluster_admin_principal_arns }
        Action    = "sts:AssumeRole"
        Condition = {
          Bool = { "aws:MultiFactorAuthPresent" = "true" }
        }
      }],
      length(var.ci_role_arns) > 0 ? [{
        Effect    = "Allow"
        Principal = { AWS = var.ci_role_arns }
        Action    = "sts:AssumeRole"
      }] : []
    )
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
