# Bootstrap managed node group (t3.medium)
# These nodes will run core services until Karpenter takes over
resource "aws_eks_node_group" "bootstrap" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "${var.cluster_name}-bootstrap"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = var.subnet_ids

  scaling_config {
    desired_size = var.bootstrap_node_count
    min_size     = var.bootstrap_node_count
    max_size     = var.bootstrap_node_count + 2
  }

  instance_types = ["t3.medium"]
  capacity_type  = "ON_DEMAND"

  # No taint needed for chained CNI mode - AWS VPC CNI handles IPAM
  # Nodes can become ready without Cilium in chained mode

  labels = {
    role = "bootstrap"
  }

  tags = merge(
    var.tags,
    {
      Name                 = "${var.cluster_name}-bootstrap-node"
      Purpose              = "bootstrap-node"
      "eks:nodegroup-name" = "${var.cluster_name}-bootstrap"
    }
  )

  # Ensure proper ordering
  depends_on = [
    aws_iam_role_policy_attachment.node_AmazonEKSWorkerNodePolicy,
    aws_iam_role_policy_attachment.node_AmazonEC2ContainerRegistryReadOnly,
    aws_iam_role_policy_attachment.node_AmazonSSMManagedInstanceCore,
    aws_iam_role_policy_attachment.node_AmazonEKS_CNI_Policy,
  ]

  lifecycle {
    ignore_changes = [scaling_config[0].desired_size]
  }
}
