################################################################################
# terraform/envs/primary/iam-admin.tf
# Cluster-admin role (Terraform + human operators)
################################################################################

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
