output "vpc_id" {
  description = "VPC ID"
  value       = data.aws_vpc.default.id
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = data.aws_vpc.default.cidr_block
}

output "worker_subnet_ids" {
  description = "List of worker subnet IDs"
  value       = data.aws_subnets.worker_subnets.ids
}

output "worker_subnets" {
  description = "Map of worker subnet details"
  value       = data.aws_subnet.worker_subnet_details
}

output "internet_gateway_id" {
  description = "Internet Gateway ID"
  value       = data.aws_internet_gateway.default.id
}

output "availability_zones" {
  description = "List of available availability zones"
  value       = data.aws_availability_zones.available.names
}
