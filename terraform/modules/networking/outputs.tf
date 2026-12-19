################################################################################
# networking/outputs.tf
################################################################################

output "vpc_id" {
  description = "ID of the created VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "IPv4 CIDR block of the VPC."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "List of public subnet IDs (one per AZ), ordered by AZ."
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "List of private subnet IDs (one per AZ), ordered by AZ. Used for EKS Fargate pods and app workloads."
  value       = aws_subnet.private[*].id
}

output "db_subnet_ids" {
  description = "List of DB subnet IDs (one per AZ), ordered by AZ. Used for RDS subnet groups."
  value       = aws_subnet.db[*].id
}

output "public_subnet_cidrs" {
  description = "IPv4 CIDR blocks of the public subnets."
  value       = aws_subnet.public[*].cidr_block
}

output "private_subnet_cidrs" {
  description = "IPv4 CIDR blocks of the private subnets."
  value       = aws_subnet.private[*].cidr_block
}

output "db_subnet_cidrs" {
  description = "IPv4 CIDR blocks of the DB subnets."
  value       = aws_subnet.db[*].cidr_block
}

output "s3_endpoint_id" {
  description = "ID of the S3 gateway VPC endpoint."
  value       = aws_vpc_endpoint.s3.id
}

output "nat_gateway_ids" {
  description = "List of NAT Gateway IDs (one per AZ)."
  value       = aws_nat_gateway.this[*].id
}

output "nat_gateway_public_ips" {
  description = "Public Elastic IP addresses of the NAT Gateways."
  value       = aws_eip.nat[*].public_ip
}

output "internet_gateway_id" {
  description = "ID of the Internet Gateway."
  value       = aws_internet_gateway.this.id
}

output "private_route_table_ids" {
  description = "List of private route table IDs (one per AZ)."
  value       = aws_route_table.private[*].id
}

output "public_route_table_id" {
  description = "ID of the public route table (shared across all public subnets)."
  value       = aws_route_table.public.id
}

output "db_route_table_id" {
  description = "ID of the DB route table (no default route — fully isolated)."
  value       = aws_route_table.db.id
}

output "db_nacl_id" {
  description = "ID of the NACL protecting DB subnets (allows TCP 5432 from private CIDRs only)."
  value       = aws_network_acl.db.id
}

output "flow_log_group_name" {
  description = "CloudWatch log group name receiving VPC flow logs."
  value       = aws_cloudwatch_log_group.flow_logs.name
}

output "flow_log_group_arn" {
  description = "CloudWatch log group ARN receiving VPC flow logs."
  value       = aws_cloudwatch_log_group.flow_logs.arn
}

output "availability_zones" {
  description = "Ordered list of AZ names used by this module."
  value       = local.azs
}
