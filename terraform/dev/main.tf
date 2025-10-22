locals {
  cluster_name_ingress_v1 = "${var.environment}-ingress-v1"
  cluster_name_backend_v1 = "${var.environment}-backend-v1"

  common_tags = {
    # Project Identification
    Project     = "eks-multi-cluster"
    ProjectCode = "eks-mc"

    # Environment
    Environment = var.environment

    # Management
    ManagedBy  = "terraform"
    Repository = "tf-kube-cilium-aws"

    # Cost Allocation
    CostCenter = "engineering"
    Owner      = "infrastructure-team"

    # Lifecycle
    CreatedBy = "terraform"
  }
}

# Get networking information
module "networking" {
  source = "../modules/networking"

  vpc_id = var.vpc_id
}

# Deploy Ingress Cluster v1
module "ingress_cluster_v1" {
  source = "../modules/eks-cluster"

  cluster_name       = local.cluster_name_ingress_v1
  cluster_type       = "ingress"
  kubernetes_version = var.kubernetes_version
  vpc_id             = var.vpc_id
  subnet_ids         = module.networking.worker_subnet_ids

  bootstrap_node_count    = var.bootstrap_node_count
  public_access_cidrs     = var.public_access_cidrs
  allowed_external_cidrs  = var.allowed_external_cidrs

  tags = merge(local.common_tags, {
    ClusterType = "ingress"
    Version     = "v1"
  })
}

# Deploy Backend Cluster v1
module "backend_cluster_v1" {
  source = "../modules/eks-cluster"

  cluster_name       = local.cluster_name_backend_v1
  cluster_type       = "backend"
  kubernetes_version = var.kubernetes_version
  vpc_id             = var.vpc_id
  subnet_ids         = module.networking.worker_subnet_ids

  bootstrap_node_count    = var.bootstrap_node_count
  public_access_cidrs     = var.public_access_cidrs
  allowed_external_cidrs  = var.allowed_external_cidrs

  tags = merge(local.common_tags, {
    ClusterType = "backend"
    Version     = "v1"
  })
}

# Note: Cilium and Karpenter installations require the clusters to be up
# These will be deployed after the clusters are ready via the provider configurations
# defined in provider.tf. Due to circular dependencies, we comment these out initially
# and uncomment after the clusters are created.

# Cilium for Ingress Cluster v1
module "cilium_ingress_v1" {
  source = "../modules/cilium"

  cluster_name     = local.cluster_name_ingress_v1
  cluster_id       = 1
  cilium_version   = var.cilium_version
  cluster_type     = "ingress"
  enable_hubble_ui = true

  tags = local.common_tags

  providers = {
    helm       = helm.ingress_v1
    kubernetes = kubernetes.ingress_v1
  }

  depends_on = [module.ingress_cluster_v1]
}

# Cilium for Backend Cluster v1
module "cilium_backend_v1" {
  source = "../modules/cilium"

  cluster_name     = local.cluster_name_backend_v1
  cluster_id       = 2
  cilium_version   = var.cilium_version
  cluster_type     = "backend"
  enable_hubble_ui = false

  tags = local.common_tags

  providers = {
    helm       = helm.backend_v1
    kubernetes = kubernetes.backend_v1
  }

  depends_on = [module.backend_cluster_v1]
}

/*
# Karpenter for Ingress Cluster v1
module "karpenter_ingress_v1" {
  source = "../modules/karpenter"

  cluster_name       = local.cluster_name_ingress_v1
  cluster_endpoint   = module.ingress_cluster_v1.cluster_endpoint
  cluster_arn        = module.ingress_cluster_v1.cluster_arn
  oidc_provider_arn  = module.ingress_cluster_v1.oidc_provider_arn
  oidc_provider_url  = module.ingress_cluster_v1.cluster_oidc_issuer_url
  node_role_arn      = module.ingress_cluster_v1.node_role_arn
  node_role_name     = module.ingress_cluster_v1.node_role_name
  karpenter_version  = var.karpenter_version

  tags = local.common_tags

  providers = {
    helm = helm.ingress_v1
  }

  depends_on = [module.cilium_ingress_v1]
}

# Karpenter for Backend Cluster v1
module "karpenter_backend_v1" {
  source = "../modules/karpenter"

  cluster_name       = local.cluster_name_backend_v1
  cluster_endpoint   = module.backend_cluster_v1.cluster_endpoint
  cluster_arn        = module.backend_cluster_v1.cluster_arn
  oidc_provider_arn  = module.backend_cluster_v1.oidc_provider_arn
  oidc_provider_url  = module.backend_cluster_v1.cluster_oidc_issuer_url
  node_role_arn      = module.backend_cluster_v1.node_role_arn
  node_role_name     = module.backend_cluster_v1.node_role_name
  karpenter_version  = var.karpenter_version

  tags = local.common_tags

  providers = {
    helm = helm.backend_v1
  }

  depends_on = [module.cilium_backend_v1]
}

# Application Load Balancer
module "alb" {
  source = "../modules/alb"

  name_prefix             = var.environment
  vpc_id                  = var.vpc_id
  subnet_ids              = module.networking.worker_subnet_ids
  allowed_cidr_blocks     = var.allowed_cidr_blocks
  node_security_group_ids = [
    module.ingress_cluster_v1.node_security_group_id,
  ]

  enable_canary = var.enable_canary
  v1_weight     = var.v1_weight
  v2_weight     = var.v2_weight

  health_check_path = "/health"

  enable_deletion_protection = false

  tags = local.common_tags

  depends_on = [
    module.ingress_cluster_v1,
    module.cilium_ingress_v1,
  ]
}
*/
