# EKS-managed security group rules
# EKS automatically creates a security group (eks-cluster-sg-*) and attaches it to cluster resources
# These rules must be added to that managed security group for LoadBalancer services to work

# Data source to get the EKS-managed security group
# This security group is created by EKS and has the tag aws:eks:cluster-name
data "aws_security_group" "eks_cluster_sg" {
  tags = {
    "aws:eks:cluster-name" = var.cluster_name
  }

  # Ensure we get the actual cluster security group, not node security groups
  filter {
    name   = "group-name"
    values = ["eks-cluster-sg-${var.cluster_name}-*"]
  }

  depends_on = [aws_eks_cluster.this]
}

# Get VPC CIDR for internal traffic rules
data "aws_vpc" "cluster_vpc" {
  id = var.vpc_id
}

# Allow access from specific external IP (client access)
resource "aws_security_group_rule" "eks_managed_nodeport_external" {
  type              = "ingress"
  from_port         = 31939
  to_port           = 31939
  protocol          = "tcp"
  security_group_id = data.aws_security_group.eks_cluster_sg.id
  cidr_blocks       = var.allowed_external_cidrs
  description       = "Allow NodePort 31939 from allowed external IPs"
}

# Allow access from VPC CIDR (NLB health checks and internal traffic)
resource "aws_security_group_rule" "eks_managed_nodeport_vpc" {
  type              = "ingress"
  from_port         = 31939
  to_port           = 31939
  protocol          = "tcp"
  security_group_id = data.aws_security_group.eks_cluster_sg.id
  cidr_blocks       = [data.aws_vpc.cluster_vpc.cidr_block]
  description       = "Allow NodePort 31939 from VPC for NLB health checks"
}

# Allow ClusterMesh NodePort traffic from VPC CIDR
# ClusterMesh uses a LoadBalancer service with a dynamically allocated NodePort (e.g., 30963)
# We allow the entire NodePort range to support any dynamically allocated port
resource "aws_security_group_rule" "eks_managed_clustermesh_nodeport_vpc" {
  type              = "ingress"
  from_port         = 30000
  to_port           = 32767
  protocol          = "tcp"
  security_group_id = data.aws_security_group.eks_cluster_sg.id
  cidr_blocks       = [data.aws_vpc.cluster_vpc.cidr_block]
  description       = "Allow ClusterMesh NodePort traffic (30000-32767) from VPC for NLB"
}
