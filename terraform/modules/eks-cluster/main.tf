resource "aws_eks_cluster" "this" {
  name     = var.cluster_name
  role_arn = aws_iam_role.cluster.arn
  version  = var.kubernetes_version

  vpc_config {
    subnet_ids              = var.subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = var.public_access_cidrs
    security_group_ids      = [aws_security_group.cluster.id]
  }

  # Access configuration for Pod Identity
  # API_AND_CONFIG_MAP allows both EKS API and ConfigMap-based access control
  access_config {
    authentication_mode = "API_AND_CONFIG_MAP"
  }

  # AWS VPC CNI will be installed automatically (chained with Cilium)
  # bootstrap_self_managed_addons defaults to true, which installs:
  # - vpc-cni
  # - kube-proxy
  # - coredns

  enabled_cluster_log_types = [
    "api",
    "audit",
    "authenticator",
    "controllerManager",
    "scheduler"
  ]

  tags = merge(
    var.tags,
    {
      Name        = var.cluster_name
      ClusterType = var.cluster_type
      K8sVersion  = var.kubernetes_version
    }
  )

  depends_on = [
    aws_iam_role_policy_attachment.cluster_AmazonEKSClusterPolicy,
  ]
}

# Install EKS Pod Identity Agent addon
resource "aws_eks_addon" "pod_identity_agent" {
  cluster_name  = aws_eks_cluster.this.name
  addon_name    = "eks-pod-identity-agent"
  addon_version = var.pod_identity_agent_version

  tags = merge(
    var.tags,
    {
      Name    = "${var.cluster_name}-pod-identity-agent"
      Purpose = "pod-identity"
      Service = "eks"
    }
  )

  depends_on = [
    aws_eks_cluster.this,
  ]
}

# Install AWS VPC CNI addon (will be chained with Cilium)
resource "aws_eks_addon" "vpc_cni" {
  cluster_name  = aws_eks_cluster.this.name
  addon_name    = "vpc-cni"
  addon_version = var.vpc_cni_addon_version

  # Enable prefix delegation for more IPs per node
  configuration_values = jsonencode({
    env = {
      ENABLE_PREFIX_DELEGATION = "true"
      WARM_PREFIX_TARGET       = "1"
    }
  })

  tags = merge(
    var.tags,
    {
      Name    = "${var.cluster_name}-vpc-cni"
      Purpose = "networking"
      Service = "eks"
    }
  )

  depends_on = [
    aws_eks_cluster.this,
  ]
}
