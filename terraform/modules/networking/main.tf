# Data sources for existing VPC and networking
data "aws_vpc" "default" {
  id = var.vpc_id
}

# Get subnets tagged for worker nodes
data "aws_subnets" "worker_subnets" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }

  tags = {
    WORKERS = "YES"
  }
}

# Get subnet details
data "aws_subnet" "worker_subnet_details" {
  for_each = toset(data.aws_subnets.worker_subnets.ids)
  id       = each.value
}

# Filter out subnets in unsupported AZs for EKS control plane
# EKS control plane doesn't support us-east-1e
locals {
  eks_supported_azs = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"]

  # Filter subnets to only include those in supported AZs
  filtered_subnet_ids = [
    for subnet_id, subnet in data.aws_subnet.worker_subnet_details :
    subnet_id if contains(local.eks_supported_azs, subnet.availability_zone)
  ]
}

# Get Internet Gateway
data "aws_internet_gateway" "default" {
  filter {
    name   = "attachment.vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Get availability zones
data "aws_availability_zones" "available" {
  state = "available"
}
