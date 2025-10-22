# Cluster security group
# NOTE: This security group is not attached to instances - EKS creates its own managed security group
# The rules here are kept for documentation purposes
resource "aws_security_group" "cluster" {
  name_prefix = "${var.cluster_name}-cluster-sg"
  description = "Security group for ${var.cluster_name} EKS cluster"
  vpc_id      = var.vpc_id

  # Allow NodePort access for LoadBalancer services
  # For production: Replace 0.0.0.0/0 with specific CIDRs:
  #   - VPC CIDR (e.g., 172.31.0.0/16) for NLB health checks
  #   - Specific external IPs (e.g., 75.188.88.158/32) for client access
  ingress {
    from_port   = 31939
    to_port     = 31939
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow NodePort 31939 for NLB health checks and client traffic"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(
    var.tags,
    {
      Name      = "${var.cluster_name}-cluster-sg"
      Purpose   = "cluster-api"
      ClusterID = var.cluster_name
    }
  )

  lifecycle {
    create_before_destroy = true
  }
}

# Node security group
resource "aws_security_group" "node" {
  name_prefix = "${var.cluster_name}-node-sg"
  description = "Security group for ${var.cluster_name} EKS nodes"
  vpc_id      = var.vpc_id

  # Allow nodes to communicate with each other
  ingress {
    from_port = 0
    to_port   = 0
    protocol  = "-1"
    self      = true
  }

  # Allow nodes to receive communication from cluster control plane
  ingress {
    from_port       = 0
    to_port         = 65535
    protocol        = "tcp"
    security_groups = [aws_security_group.cluster.id]
  }

  # Allow all outbound traffic
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(
    var.tags,
    {
      Name                                        = "${var.cluster_name}-node-sg"
      Purpose                                     = "eks-nodes"
      ClusterID                                   = var.cluster_name
      "kubernetes.io/cluster/${var.cluster_name}" = "owned"
    }
  )

  lifecycle {
    create_before_destroy = true
  }
}

# Allow cluster to communicate with nodes
resource "aws_security_group_rule" "cluster_to_node" {
  type                     = "egress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  security_group_id        = aws_security_group.cluster.id
  source_security_group_id = aws_security_group.node.id
}

# Allow nodes to communicate with cluster API
resource "aws_security_group_rule" "node_to_cluster" {
  type                     = "ingress"
  from_port                = 443
  to_port                  = 443
  protocol                 = "tcp"
  security_group_id        = aws_security_group.cluster.id
  source_security_group_id = aws_security_group.node.id
}

# Allow NodePort access for LoadBalancer services
# NOTE: This rule is on the Terraform-managed security group which is not attached to instances
# The actual rules must be added to the EKS-managed security group (eks-cluster-sg-*) manually or via:
#   aws ec2 authorize-security-group-ingress --group-id <eks-sg-id> --protocol tcp --port 31939 \
#     --cidr <VPC_CIDR> (for NLB health checks) and --cidr <EXTERNAL_IP>/32 (for client access)
resource "aws_security_group_rule" "node_nodeport_ingress" {
  type              = "ingress"
  from_port         = 31939
  to_port           = 31939
  protocol          = "tcp"
  security_group_id = aws_security_group.node.id
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "Allow NodePort 31939 for NLB health checks and client traffic"
}
