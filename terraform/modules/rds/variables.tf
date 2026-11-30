###############################################################################
# terraform/modules/rds/variables.tf
###############################################################################

variable "environment" {
  description = "Deployment environment name (e.g. primary, dr, staging). Used as a name prefix for all resources."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.environment))
    error_message = "environment must start with a lowercase letter, contain only lowercase letters, digits, and hyphens, and be 2–21 characters."
  }
}

variable "db_name" {
  description = "Name of the initial PostgreSQL database to create."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,62}$", var.db_name))
    error_message = "db_name must start with a letter and contain only letters, digits, and underscores (max 63 characters)."
  }
}

variable "db_username" {
  description = "Master username for the PostgreSQL instance. Must not be 'postgres' or other reserved names."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,15}$", var.db_username)) && !contains(
      ["postgres", "admin", "root", "master", "rdsadmin", "rdsrepladmin"],
      lower(var.db_username)
    )
    error_message = "db_username must start with a letter, contain only letters/digits/underscores (max 16 chars), and must not be a reserved name (postgres, admin, root, master, rdsadmin, rdsrepladmin)."
  }
}

variable "db_subnet_ids" {
  description = "List of private subnet IDs in which to place the RDS DB subnet group. Requires at least two subnets in different AZs (required for multi-AZ)."
  type        = list(string)

  validation {
    condition     = length(var.db_subnet_ids) >= 2
    error_message = "db_subnet_ids must contain at least two subnet IDs (one per AZ) to support multi-AZ deployments."
  }
}

variable "private_subnet_cidrs" {
  description = "List of private subnet CIDR blocks that are permitted to reach the RDS instance on port 5432. One security group ingress rule is created per CIDR."
  type        = list(string)

  validation {
    condition = alltrue([
      for cidr in var.private_subnet_cidrs :
      can(cidrnetmask(cidr))
    ])
    error_message = "All entries in private_subnet_cidrs must be valid CIDR notation (e.g. 10.0.1.0/24)."
  }
}

variable "vpc_id" {
  description = "ID of the VPC in which to create the RDS security group."
  type        = string

  validation {
    condition     = can(regex("^vpc-[a-f0-9]{8,17}$", var.vpc_id))
    error_message = "vpc_id must be a valid VPC ID (e.g. vpc-0123456789abcdef0)."
  }
}
