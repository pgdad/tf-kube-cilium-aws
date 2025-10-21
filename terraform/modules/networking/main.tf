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
    WORKERS = "yes"
  }
}

# Get subnet details
data "aws_subnet" "worker_subnet_details" {
  for_each = toset(data.aws_subnets.worker_subnets.ids)
  id       = each.value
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
