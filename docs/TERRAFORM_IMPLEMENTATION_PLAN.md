# Terraform Implementation Plan for Multi-Cluster EKS Architecture

## Overview

This document outlines the comprehensive implementation plan for deploying the multi-cluster EKS architecture using Terraform as Infrastructure as Code (IaC). The implementation follows modular design principles for reusability and maintainability.

**Key Configuration Notes**:
- Single environment: `dev`
- State management: Local state file (`terraform.tfstate`)
- All infrastructure will be deployed in the `dev` environment
- State file will be stored locally in `terraform/dev/` directory

## Prerequisites

- Terraform >= 1.5.0
- AWS CLI configured with `adfs` profile
- kubectl >= 1.28
- Helm >= 3.12
- AWS Region: us-east-1
- Existing VPC: vpc-0d27233cedf295a99
- Tagged subnets with `WORKERS=yes`

## Terraform Project Structure

```
tf-kube-cilium-aws/
├── terraform/
│   ├── dev/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── terraform.tfvars
│   │   └── provider.tf
│   ├── modules/
│   │   ├── eks-cluster/
│   │   │   ├── main.tf           # EKS cluster with BYOCNI
│   │   │   ├── variables.tf
│   │   │   ├── outputs.tf
│   │   │   ├── iam.tf            # Cluster and node IAM roles
│   │   │   ├── security_groups.tf
│   │   │   └── managed_node_group.tf
│   │   ├── karpenter/
│   │   │   ├── main.tf           # Karpenter Helm chart
│   │   │   ├── variables.tf
│   │   │   ├── outputs.tf
│   │   │   ├── iam.tf            # Karpenter IAM roles
│   │   │   ├── sqs.tf            # Spot interruption queue
│   │   │   └── node_pools.tf    # NodePool and EC2NodeClass CRDs
│   │   ├── cilium/
│   │   │   ├── main.tf           # Cilium Helm chart
│   │   │   ├── variables.tf
│   │   │   ├── outputs.tf
│   │   │   ├── values.tf         # Cilium values generation
│   │   │   └── nlb.tf            # ClusterMesh NLB
│   │   ├── alb/
│   │   │   ├── main.tf           # ALB with target groups
│   │   │   ├── variables.tf
│   │   │   ├── outputs.tf
│   │   │   ├── security_groups.tf
│   │   │   └── listeners.tf      # Listener rules for canary
│   │   └── networking/
│   │       ├── main.tf           # Data sources for VPC/subnets
│   │       ├── variables.tf
│   │       └── outputs.tf
│   └── scripts/
│       ├── install-cilium.sh
│       ├── setup-clustermesh.sh
│       ├── deploy-karpenter-crds.sh
│       └── adjust-canary.sh
├── docs/
│   ├── ARCHITECTURE.md
│   ├── TERRAFORM_IMPLEMENTATION_PLAN.md (this file)
│   └── infrastructure-discovery.md
└── README.md
```

## Resource Tagging Strategy

### Overview

All AWS resources created by Terraform will be tagged with a comprehensive set of tags to enable:
- Resource identification and ownership
- Cost allocation and tracking
- Environment segregation
- Automation and lifecycle management
- Compliance and audit requirements

### Tagging Schema

#### Common Tags (Applied to All Resources)

All Terraform-managed resources will include these mandatory tags:

```hcl
locals {
  common_tags = {
    # Project Identification
    Project     = "eks-multi-cluster"
    ProjectCode = "eks-mc"

    # Environment
    Environment = var.environment  # e.g., "dev"

    # Management
    ManagedBy   = "terraform"
    Repository  = "tf-kube-cilium-aws"

    # Cost Allocation
    CostCenter  = "engineering"
    Owner       = "infrastructure-team"

    # Lifecycle
    CreatedBy   = "terraform"
    CreatedDate = formatdate("YYYY-MM-DD", timestamp())
  }
}
```

#### Resource-Specific Tags

In addition to common tags, resources will have specific tags based on their type and purpose:

**EKS Clusters:**
```hcl
tags = merge(local.common_tags, {
  Name        = var.cluster_name
  ClusterType = "ingress" | "backend"
  Version     = "v1" | "v2"
  K8sVersion  = var.kubernetes_version
})
```

**Security Groups:**
```hcl
tags = merge(local.common_tags, {
  Name      = "${var.cluster_name}-node-sg"
  Purpose   = "eks-nodes" | "alb" | "cluster-api"
  ClusterID = var.cluster_name
})
```

**IAM Roles:**
```hcl
tags = merge(local.common_tags, {
  Name    = "${var.cluster_name}-node-role"
  Purpose = "eks-node" | "karpenter-controller" | "cluster-service"
  Service = "eks" | "karpenter"
})
```

**Load Balancers:**
```hcl
tags = merge(local.common_tags, {
  Name    = "${var.environment}-alb"
  Purpose = "ingress-gateway"
  Type    = "application-load-balancer"
})
```

**SQS Queues:**
```hcl
tags = merge(local.common_tags, {
  Name    = "${var.cluster_name}-karpenter"
  Purpose = "spot-interruption-handling"
  Service = "karpenter"
})
```

#### Kubernetes Resource Tags

EC2 instances launched by EKS and Karpenter will include additional tags:

```hcl
# EKS-managed nodes
"kubernetes.io/cluster/${var.cluster_name}" = "owned"
"eks:cluster-name"                          = var.cluster_name
"eks:nodegroup-name"                        = var.node_group_name

# Karpenter-managed nodes
"karpenter.sh/discovery"                    = var.cluster_name
"karpenter.sh/nodepool"                     = var.nodepool_name
```

### Tag Value Conventions

- **ManagedBy Values:**
  - `terraform` - Resources created and managed by Terraform
  - `manual` - Resources created manually (existing VPC, subnets)
  - `kubernetes` - Resources created by Kubernetes controllers (e.g., LoadBalancers from Services)
  - `karpenter` - EC2 instances created by Karpenter

- **Environment Values:**
  - `dev` - Development environment

- **Name Convention:**
  - Format: `{environment}-{resource-type}-{purpose}`
  - Example: `dev-ingress-v1`, `dev-alb`, `dev-karpenter-queue`

### Pre-existing Resources

Resources that exist before Terraform (VPC, subnets, Internet Gateway) should be tagged manually to maintain consistency:

```bash
# Tag existing VPC
aws ec2 create-tags \
  --resources vpc-0d27233cedf295a99 \
  --tags \
    Key=Project,Value=eks-multi-cluster \
    Key=Environment,Value=dev \
    Key=ManagedBy,Value=manual \
    Key=Name,Value=default-vpc

# Tag existing subnets with WORKERS=yes
for subnet in $(aws ec2 describe-subnets \
  --filters "Name=tag:WORKERS,Values=yes" \
  --query 'Subnets[*].SubnetId' --output text); do
  aws ec2 create-tags \
    --resources $subnet \
    --tags \
      Key=Project,Value=eks-multi-cluster \
      Key=Environment,Value=dev \
      Key=ManagedBy,Value=manual
done

# Tag Internet Gateway
aws ec2 create-tags \
  --resources igw-0d7e70c8f6016e461 \
  --tags \
    Key=Project,Value=eks-multi-cluster \
    Key=Environment,Value=dev \
    Key=ManagedBy,Value=manual \
    Key=Name,Value=default-igw
```

### Tag Validation

To ensure all resources are properly tagged, add validation in Terraform:

**terraform/dev/locals.tf:**
```hcl
locals {
  required_tags = [
    "Project",
    "Environment",
    "ManagedBy",
    "Name",
  ]
}
```

### Cost Tracking Queries

With proper tagging, you can track costs using AWS Cost Explorer:

```bash
# Get costs by project
aws ce get-cost-and-usage \
  --time-period Start=2025-10-01,End=2025-10-31 \
  --granularity MONTHLY \
  --metrics "BlendedCost" \
  --group-by Type=TAG,Key=Project

# Get costs by environment
aws ce get-cost-and-usage \
  --time-period Start=2025-10-01,End=2025-10-31 \
  --granularity MONTHLY \
  --metrics "BlendedCost" \
  --group-by Type=TAG,Key=Environment

# Get costs by cluster
aws ce get-cost-and-usage \
  --time-period Start=2025-10-01,End=2025-10-31 \
  --granularity MONTHLY \
  --metrics "BlendedCost" \
  --filter file://cluster-filter.json
```

### Resource Inventory

List all project resources using tags:

```bash
# Find all Terraform-managed resources
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=ManagedBy,Values=terraform \
                Key=Project,Values=eks-multi-cluster

# Find all resources in dev environment
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=Environment,Values=dev \
                Key=Project,Values=eks-multi-cluster

# Find all EKS-related resources
aws resourcegroupstaggingapi get-resources \
  --resource-type-filters eks ec2:instance ec2:security-group \
  --tag-filters Key=Project,Values=eks-multi-cluster
```

### Cleanup and Lifecycle Management

Tags enable easy cleanup of project resources:

```bash
# Script to delete all Terraform-managed resources by tag
#!/bin/bash
RESOURCES=$(aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=ManagedBy,Values=terraform \
                Key=Project,Values=eks-multi-cluster \
  --query 'ResourceTagMappingList[*].ResourceARN' \
  --output text)

# Process each resource for deletion
# (Requires careful implementation - use terraform destroy instead)
```

## Implementation Phases

### Phase 1: Terraform Project Setup and State Management

**Duration**: 30 minutes

**Objectives**:
- Initialize Terraform project structure
- Configure local state storage
- Configure providers and versions

**Tasks**:

1. **Create Terraform directory structure**:
   ```bash
   mkdir -p terraform/dev
   mkdir -p terraform/modules/{eks-cluster,karpenter,cilium,alb,networking}
   mkdir -p terraform/scripts
   ```

2. **Create provider configuration** (terraform/dev/provider.tf):
   ```hcl
   terraform {
     required_version = ">= 1.5.0"
     required_providers {
       aws = {
         source  = "hashicorp/aws"
         version = "~> 5.0"
       }
       kubernetes = {
         source  = "hashicorp/kubernetes"
         version = "~> 2.23"
       }
       helm = {
         source  = "hashicorp/helm"
         version = "~> 2.11"
       }
       kubectl = {
         source  = "gavinbunney/kubectl"
         version = "~> 1.14"
       }
     }
   }

   provider "aws" {
     region  = var.aws_region
     profile = var.aws_profile
   }
   ```

3. **Note on State Management**:
   - Terraform will use local state file: `terraform.tfstate`
   - State file will be created in `terraform/dev/` directory
   - **IMPORTANT**: Add `*.tfstate*` to `.gitignore` to avoid committing state files
   - For production, consider migrating to remote state (S3) later

**Deliverables**:
- Terraform directory structure created
- Local state configuration (default)
- Provider versions locked

---

### Phase 2: Foundational AWS Infrastructure

**Duration**: 2-3 hours

**Objectives**:
- Discover and reference existing VPC and subnets
- Create base IAM roles and policies
- Setup security groups for all components
- Create shared resources

**Tasks**:

1. **Create networking module** (modules/networking/main.tf):
   ```hcl
   # Data sources for existing VPC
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
   ```

2. **Create shared security groups** (dev/security_groups.tf):
   - ALB security group (ingress from specific IPs, egress to node groups)
   - Base node security group (template for all clusters)
   - ClusterMesh security group (for cross-cluster communication)

3. **Create base IAM policies** (dev/iam.tf):
   - EKS cluster service role base policy
   - Node IAM role base policy
   - Karpenter controller policy
   - ALB ingress controller policy (if needed)

**Deliverables**:
- Networking module with VPC discovery
- Base security groups
- IAM roles and policies
- Outputs for use in cluster modules

---

### Phase 3: EKS Cluster Module

**Duration**: 4-6 hours

**Objectives**:
- Create reusable EKS cluster module with BYOCNI support
- Configure cluster IAM roles and OIDC provider
- Setup bootstrap managed node group
- Enable cluster addons (only non-CNI ones)

**Module Structure** (modules/eks-cluster/):

1. **main.tf** - Core EKS cluster resource:
   ```hcl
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

     # BYOCNI - Do not install VPC CNI
     # Cilium will be installed separately
     bootstrap_self_managed_addons = false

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
         ClusterType = var.cluster_type  # "ingress" or "backend"
         K8sVersion  = var.kubernetes_version
       }
     )
   }
   ```

2. **iam.tf** - Cluster and node IAM roles:
   ```hcl
   # Cluster IAM role
   resource "aws_iam_role" "cluster" {
     name = "${var.cluster_name}-cluster-role"

     assume_role_policy = jsonencode({
       Version = "2012-10-17"
       Statement = [{
         Action = "sts:AssumeRole"
         Effect = "Allow"
         Principal = {
           Service = "eks.amazonaws.com"
         }
       }]
     })

     tags = merge(
       var.tags,
       {
         Name    = "${var.cluster_name}-cluster-role"
         Purpose = "cluster-service"
         Service = "eks"
       }
     )
   }

   resource "aws_iam_role_policy_attachment" "cluster_AmazonEKSClusterPolicy" {
     policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
     role       = aws_iam_role.cluster.name
   }

   # OIDC provider for IRSA
   data "tls_certificate" "cluster" {
     url = aws_eks_cluster.this.identity[0].oidc[0].issuer
   }

   resource "aws_iam_openid_connect_provider" "cluster" {
     client_id_list  = ["sts.amazonaws.com"]
     thumbprint_list = [data.tls_certificate.cluster.certificates[0].sha1_fingerprint]
     url             = aws_eks_cluster.this.identity[0].oidc[0].issuer
   }

   # Node IAM role
   resource "aws_iam_role" "node" {
     name = "${var.cluster_name}-node-role"

     assume_role_policy = jsonencode({
       Version = "2012-10-17"
       Statement = [{
         Action = "sts:AssumeRole"
         Effect = "Allow"
         Principal = {
           Service = "ec2.amazonaws.com"
         }
       }]
     })

     tags = merge(
       var.tags,
       {
         Name    = "${var.cluster_name}-node-role"
         Purpose = "eks-node"
         Service = "eks"
       }
     )
   }

   resource "aws_iam_role_policy_attachment" "node_AmazonEKSWorkerNodePolicy" {
     policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
     role       = aws_iam_role.node.name
   }

   resource "aws_iam_role_policy_attachment" "node_AmazonEC2ContainerRegistryReadOnly" {
     policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
     role       = aws_iam_role.node.name
   }

   resource "aws_iam_role_policy_attachment" "node_AmazonSSMManagedInstanceCore" {
     policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
     role       = aws_iam_role.node.name
   }
   ```

3. **security_groups.tf** - Cluster and node security groups:
   ```hcl
   # Cluster security group
   resource "aws_security_group" "cluster" {
     name_prefix = "${var.cluster_name}-cluster-sg"
     description = "Security group for ${var.cluster_name} EKS cluster"
     vpc_id      = var.vpc_id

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
   ```

4. **managed_node_group.tf** - Bootstrap node group:
   ```hcl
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

     # Taint bootstrap nodes so only system pods run on them
     taint {
       key    = "node.cilium.io/agent-not-ready"
       value  = "true"
       effect = "NO_EXECUTE"
     }

     labels = {
       role = "bootstrap"
     }

     tags = merge(
       var.tags,
       {
         Name                   = "${var.cluster_name}-bootstrap-node"
         Purpose                = "bootstrap-node"
         "eks:nodegroup-name"   = "${var.cluster_name}-bootstrap"
       }
     )

     # Ensure proper ordering
     depends_on = [
       aws_iam_role_policy_attachment.node_AmazonEKSWorkerNodePolicy,
       aws_iam_role_policy_attachment.node_AmazonEC2ContainerRegistryReadOnly,
     ]
   }
   ```

5. **outputs.tf** - Export cluster information:
   ```hcl
   output "cluster_id" {
     description = "EKS cluster ID"
     value       = aws_eks_cluster.this.id
   }

   output "cluster_arn" {
     description = "EKS cluster ARN"
     value       = aws_eks_cluster.this.arn
   }

   output "cluster_endpoint" {
     description = "EKS cluster endpoint"
     value       = aws_eks_cluster.this.endpoint
   }

   output "cluster_security_group_id" {
     description = "Security group ID attached to the EKS cluster"
     value       = aws_security_group.cluster.id
   }

   output "node_security_group_id" {
     description = "Security group ID attached to the EKS nodes"
     value       = aws_security_group.node.id
   }

   output "cluster_certificate_authority_data" {
     description = "Base64 encoded certificate data"
     value       = aws_eks_cluster.this.certificate_authority[0].data
     sensitive   = true
   }

   output "cluster_oidc_issuer_url" {
     description = "The URL on the EKS cluster OIDC Issuer"
     value       = aws_eks_cluster.this.identity[0].oidc[0].issuer
   }

   output "oidc_provider_arn" {
     description = "ARN of the OIDC Provider"
     value       = aws_iam_openid_connect_provider.cluster.arn
   }

   output "node_role_arn" {
     description = "ARN of the node IAM role"
     value       = aws_iam_role.node.arn
   }

   output "node_role_name" {
     description = "Name of the node IAM role"
     value       = aws_iam_role.node.name
   }
   ```

**Deliverables**:
- Reusable EKS cluster module
- BYOCNI-ready configuration
- Bootstrap node group
- OIDC provider for IRSA
- Proper security groups

---

### Phase 4: Karpenter Module

**Duration**: 3-4 hours

**Objectives**:
- Create Karpenter Terraform module
- Setup Karpenter IAM roles with IRSA
- Create SQS queue for spot interruption handling
- Deploy Karpenter CRDs (NodePool, EC2NodeClass)
- Install Karpenter via Helm

**Module Structure** (modules/karpenter/):

1. **iam.tf** - Karpenter controller IAM role:
   ```hcl
   # Karpenter controller IAM role (IRSA)
   data "aws_iam_policy_document" "karpenter_controller_assume_role" {
     statement {
       actions = ["sts:AssumeRoleWithWebIdentity"]
       effect  = "Allow"

       principals {
         type        = "Federated"
         identifiers = [var.oidc_provider_arn]
       }

       condition {
         test     = "StringEquals"
         variable = "${replace(var.oidc_provider_url, "https://", "")}:sub"
         values   = ["system:serviceaccount:karpenter:karpenter"]
       }

       condition {
         test     = "StringEquals"
         variable = "${replace(var.oidc_provider_url, "https://", "")}:aud"
         values   = ["sts.amazonaws.com"]
       }
     }
   }

   resource "aws_iam_role" "karpenter_controller" {
     name               = "${var.cluster_name}-karpenter-controller"
     assume_role_policy = data.aws_iam_policy_document.karpenter_controller_assume_role.json

     tags = merge(
       var.tags,
       {
         Name    = "${var.cluster_name}-karpenter-controller"
         Purpose = "karpenter-controller"
         Service = "karpenter"
       }
     )
   }

   # Karpenter controller policy
   resource "aws_iam_policy" "karpenter_controller" {
     name = "${var.cluster_name}-karpenter-controller"

     policy = jsonencode({
       Version = "2012-10-17"
       Statement = [
         {
           Effect = "Allow"
           Action = [
             "ec2:CreateFleet",
             "ec2:CreateLaunchTemplate",
             "ec2:CreateTags",
             "ec2:DescribeAvailabilityZones",
             "ec2:DescribeImages",
             "ec2:DescribeInstances",
             "ec2:DescribeInstanceTypeOfferings",
             "ec2:DescribeInstanceTypes",
             "ec2:DescribeLaunchTemplates",
             "ec2:DescribeSecurityGroups",
             "ec2:DescribeSpotPriceHistory",
             "ec2:DescribeSubnets",
             "ec2:DeleteLaunchTemplate",
             "ec2:RunInstances",
             "ec2:TerminateInstances",
           ]
           Resource = "*"
         },
         {
           Effect = "Allow"
           Action = [
             "iam:PassRole",
           ]
           Resource = var.node_role_arn
         },
         {
           Effect = "Allow"
           Action = [
             "eks:DescribeCluster",
           ]
           Resource = var.cluster_arn
         },
         {
           Effect = "Allow"
           Action = [
             "sqs:DeleteMessage",
             "sqs:GetQueueAttributes",
             "sqs:GetQueueUrl",
             "sqs:ReceiveMessage",
           ]
           Resource = aws_sqs_queue.karpenter.arn
         },
       ]
     })
   }

   resource "aws_iam_role_policy_attachment" "karpenter_controller" {
     role       = aws_iam_role.karpenter_controller.name
     policy_arn = aws_iam_policy.karpenter_controller.arn
   }
   ```

2. **sqs.tf** - Spot interruption handling:
   ```hcl
   resource "aws_sqs_queue" "karpenter" {
     name                      = "${var.cluster_name}-karpenter"
     message_retention_seconds = 300
     sqs_managed_sse_enabled   = true

     tags = merge(
       var.tags,
       {
         Name    = "${var.cluster_name}-karpenter"
         Purpose = "spot-interruption-handling"
         Service = "karpenter"
       }
     )
   }

   resource "aws_sqs_queue_policy" "karpenter" {
     queue_url = aws_sqs_queue.karpenter.url

     policy = jsonencode({
       Version = "2012-10-17"
       Statement = [
         {
           Effect = "Allow"
           Principal = {
             Service = [
               "events.amazonaws.com",
               "sqs.amazonaws.com",
             ]
           }
           Action   = "sqs:SendMessage"
           Resource = aws_sqs_queue.karpenter.arn
         },
       ]
     })
   }

   # EventBridge rules for spot interruptions
   resource "aws_cloudwatch_event_rule" "karpenter_spot_interruption" {
     name_prefix = "${var.cluster_name}-karpenter-spot-"
     description = "Karpenter spot instance interruption warning"

     event_pattern = jsonencode({
       source      = ["aws.ec2"]
       detail-type = ["EC2 Spot Instance Interruption Warning"]
     })
   }

   resource "aws_cloudwatch_event_target" "karpenter_spot_interruption" {
     rule      = aws_cloudwatch_event_rule.karpenter_spot_interruption.name
     target_id = "KarpenterSpotInterruptionQueue"
     arn       = aws_sqs_queue.karpenter.arn
   }

   # EventBridge rules for instance rebalance
   resource "aws_cloudwatch_event_rule" "karpenter_rebalance" {
     name_prefix = "${var.cluster_name}-karpenter-rebalance-"
     description = "Karpenter instance rebalance recommendation"

     event_pattern = jsonencode({
       source      = ["aws.ec2"]
       detail-type = ["EC2 Instance Rebalance Recommendation"]
     })
   }

   resource "aws_cloudwatch_event_target" "karpenter_rebalance" {
     rule      = aws_cloudwatch_event_rule.karpenter_rebalance.name
     target_id = "KarpenterRebalanceQueue"
     arn       = aws_sqs_queue.karpenter.arn
   }

   # EventBridge rules for scheduled changes
   resource "aws_cloudwatch_event_rule" "karpenter_scheduled_change" {
     name_prefix = "${var.cluster_name}-karpenter-scheduled-"
     description = "Karpenter instance scheduled change"

     event_pattern = jsonencode({
       source      = ["aws.health"]
       detail-type = ["AWS Health Event"]
     })
   }

   resource "aws_cloudwatch_event_target" "karpenter_scheduled_change" {
     rule      = aws_cloudwatch_event_rule.karpenter_scheduled_change.name
     target_id = "KarpenterScheduledChangeQueue"
     arn       = aws_sqs_queue.karpenter.arn
   }
   ```

3. **main.tf** - Karpenter Helm installation:
   ```hcl
   resource "helm_release" "karpenter" {
     namespace        = "karpenter"
     create_namespace = true

     name       = "karpenter"
     repository = "oci://public.ecr.aws/karpenter"
     chart      = "karpenter"
     version    = var.karpenter_version

     values = [
       yamlencode({
         settings = {
           clusterName     = var.cluster_name
           clusterEndpoint = var.cluster_endpoint
           interruptionQueue = aws_sqs_queue.karpenter.name
         }
         serviceAccount = {
           annotations = {
             "eks.amazonaws.com/role-arn" = aws_iam_role.karpenter_controller.arn
           }
         }
         controller = {
           resources = {
             requests = {
               cpu    = "100m"
               memory = "256Mi"
             }
             limits = {
               cpu    = "1000m"
               memory = "1Gi"
             }
           }
         }
       })
     ]

     depends_on = [
       aws_iam_role_policy_attachment.karpenter_controller,
     ]
   }
   ```

4. **node_pools.tf** - NodePool and EC2NodeClass CRDs:
   ```hcl
   # EC2NodeClass - Defines the launch template configuration
   resource "kubectl_manifest" "ec2_node_class" {
     yaml_body = yamlencode({
       apiVersion = "karpenter.k8s.aws/v1"
       kind       = "EC2NodeClass"
       metadata = {
         name = "${var.cluster_name}-default"
       }
       spec = {
         amiFamily = "AL2"
         role      = var.node_role_name
         subnetSelectorTerms = [
           {
             tags = {
               "WORKERS" = "yes"
             }
           }
         ]
         securityGroupSelectorTerms = [
           {
             tags = {
               "kubernetes.io/cluster/${var.cluster_name}" = "owned"
             }
           }
         ]
         blockDeviceMappings = [
           {
             deviceName = "/dev/xvda"
             ebs = {
               volumeSize          = "20Gi"
               volumeType          = "gp3"
               encrypted           = true
               deleteOnTermination = true
             }
           }
         ]
         userData = base64encode(templatefile("${path.module}/userdata.sh", {
           cluster_name        = var.cluster_name
           cluster_endpoint    = var.cluster_endpoint
           cluster_ca_data     = var.cluster_certificate_authority_data
           enable_cilium_eni   = true
         }))
         tags = merge(
           var.tags,
           {
             Name                     = "${var.cluster_name}-karpenter-node"
             "karpenter.sh/discovery" = var.cluster_name
             "karpenter.sh/nodepool"  = "${var.cluster_name}-default"
             ManagedBy                = "karpenter"  # Override to indicate Karpenter-created
           }
         )
       }
     })

     depends_on = [helm_release.karpenter]
   }

   # NodePool - Defines the provisioning constraints
   resource "kubectl_manifest" "node_pool" {
     yaml_body = yamlencode({
       apiVersion = "karpenter.sh/v1"
       kind       = "NodePool"
       metadata = {
         name = "${var.cluster_name}-default"
       }
       spec = {
         template = {
           spec = {
             nodeClassRef = {
               group = "karpenter.k8s.aws"
               kind  = "EC2NodeClass"
               name  = "${var.cluster_name}-default"
             }
             requirements = [
               {
                 key      = "karpenter.sh/capacity-type"
                 operator = "In"
                 values   = ["spot", "on-demand"]
               },
               {
                 key      = "kubernetes.io/arch"
                 operator = "In"
                 values   = ["amd64"]
               },
               {
                 key      = "karpenter.k8s.aws/instance-family"
                 operator = "In"
                 values   = ["t3", "t3a", "m6a", "m7a", "c6i", "c7i"]
               },
               {
                 key      = "karpenter.k8s.aws/instance-generation"
                 operator = "Gt"
                 values   = ["5"]
               }
             ]
             taints = []
           }
         }
         limits = {
           cpu    = var.node_pool_cpu_limit
           memory = var.node_pool_memory_limit
         }
         disruption = {
           consolidationPolicy = "WhenEmptyOrUnderutilized"
           consolidateAfter    = "30s"
           budgets = [
             {
               nodes = "10%"
             }
           ]
         }
         weight = var.node_pool_weight
       }
     })

     depends_on = [kubectl_manifest.ec2_node_class]
   }
   ```

**Deliverables**:
- Karpenter module with IRSA
- Spot interruption handling
- NodePool and EC2NodeClass CRDs
- Karpenter Helm chart deployed

---

### Phase 5: Cilium Module

**Duration**: 4-5 hours

**Objectives**:
- Create Cilium Terraform module
- Deploy Cilium as CNI replacement (BYOCNI)
- Setup ClusterMesh configuration
- Create internal NLB for ClusterMesh API
- Enable Hubble for observability

**Module Structure** (modules/cilium/):

1. **main.tf** - Cilium Helm installation:
   ```hcl
   resource "helm_release" "cilium" {
     namespace        = "kube-system"
     create_namespace = false

     name       = "cilium"
     repository = "https://helm.cilium.io/"
     chart      = "cilium"
     version    = var.cilium_version

     values = [
       yamlencode({
         cluster = {
           name = var.cluster_name
           id   = var.cluster_id
         }

         # ENI mode for AWS
         eni = {
           enabled = true
         }
         ipam = {
           mode = "eni"
         }

         # Disable kube-proxy
         kubeProxyReplacement = true

         # ClusterMesh configuration
         clustermesh = {
           useAPIServer = true
           apiserver = {
             service = {
               type = "LoadBalancer"
               annotations = {
                 "service.beta.kubernetes.io/aws-load-balancer-type"     = "nlb"
                 "service.beta.kubernetes.io/aws-load-balancer-internal" = "true"
               }
             }
             tls = {
               auto = {
                 method = "helm"
               }
             }
           }
         }

         # Hubble for observability
         hubble = {
           enabled = true
           relay = {
             enabled = true
           }
           ui = {
             enabled = var.enable_hubble_ui
             service = {
               type = var.cluster_type == "ingress" ? "NodePort" : "ClusterIP"
               nodePort = var.cluster_type == "ingress" ? 30081 : null
             }
           }
         }

         # Operator configuration
         operator = {
           replicas = 2
         }

         # Resource requests/limits
         resources = {
           requests = {
             cpu    = "100m"
             memory = "128Mi"
           }
           limits = {
             cpu    = "1000m"
             memory = "1Gi"
           }
         }
       })
     ]

     # Wait for nodes to be ready before installing Cilium
     wait          = true
     wait_for_jobs = true
     timeout       = 600
   }
   ```

2. **nlb.tf** - Get ClusterMesh NLB information:
   ```hcl
   # Data source to get the NLB created by Cilium
   data "kubernetes_service" "clustermesh" {
     metadata {
       name      = "clustermesh-apiserver"
       namespace = "kube-system"
     }

     depends_on = [helm_release.cilium]
   }
   ```

3. **outputs.tf**:
   ```hcl
   output "cilium_release_status" {
     value = helm_release.cilium.status
   }

   output "clustermesh_service_hostname" {
     description = "ClusterMesh API server NLB hostname"
     value       = try(data.kubernetes_service.clustermesh.status[0].load_balancer[0].ingress[0].hostname, "")
   }

   output "clustermesh_service_ip" {
     description = "ClusterMesh API server NLB IP"
     value       = try(data.kubernetes_service.clustermesh.status[0].load_balancer[0].ingress[0].ip, "")
   }
   ```

**Deliverables**:
- Cilium module with ClusterMesh support
- Internal NLB for ClusterMesh API
- Hubble UI enabled
- ENI mode configured

---

### Phase 6: ALB Module

**Duration**: 3-4 hours

**Objectives**:
- Create ALB with security groups
- Setup target groups for ingress clusters
- Configure listener rules for canary routing
- Enable sticky sessions

**Module Structure** (modules/alb/):

1. **security_groups.tf**:
   ```hcl
   resource "aws_security_group" "alb" {
     name_prefix = "${var.name_prefix}-alb-sg"
     description = "Security group for ALB"
     vpc_id      = var.vpc_id

     # Ingress from specified IPs only
     dynamic "ingress" {
       for_each = var.allowed_cidr_blocks
       content {
         from_port   = 80
         to_port     = 80
         protocol    = "tcp"
         cidr_blocks = [ingress.value]
       }
     }

     dynamic "ingress" {
       for_each = var.allowed_cidr_blocks
       content {
         from_port   = 443
         to_port     = 443
         protocol    = "tcp"
         cidr_blocks = [ingress.value]
       }
     }

     # Egress to node security groups on NodePort
     egress {
       from_port       = 30080
       to_port         = 30080
       protocol        = "tcp"
       security_groups = var.node_security_group_ids
     }

     tags = merge(
       var.tags,
       {
         Name    = "${var.name_prefix}-alb-sg"
         Purpose = "alb"
       }
     )
   }

   # Allow ALB to reach nodes
   resource "aws_security_group_rule" "alb_to_nodes" {
     for_each = toset(var.node_security_group_ids)

     type                     = "ingress"
     from_port                = 30080
     to_port                  = 30080
     protocol                 = "tcp"
     security_group_id        = each.value
     source_security_group_id = aws_security_group.alb.id
   }
   ```

2. **main.tf** - ALB and target groups:
   ```hcl
   resource "aws_lb" "main" {
     name               = "${var.name_prefix}-alb"
     internal           = false
     load_balancer_type = "application"
     security_groups    = [aws_security_group.alb.id]
     subnets            = var.subnet_ids

     enable_deletion_protection = var.enable_deletion_protection
     enable_http2              = true

     tags = merge(
       var.tags,
       {
         Name    = "${var.name_prefix}-alb"
         Purpose = "ingress-gateway"
         Type    = "application-load-balancer"
       }
     )
   }

   # Target group for ingress cluster v1
   resource "aws_lb_target_group" "ingress_v1" {
     name_prefix = "ing-v1"
     port        = 30080
     protocol    = "HTTP"
     vpc_id      = var.vpc_id
     target_type = "instance"

     health_check {
       enabled             = true
       healthy_threshold   = 2
       unhealthy_threshold = 2
       timeout             = 5
       interval            = 30
       path                = var.health_check_path
       protocol            = "HTTP"
       matcher             = "200-399"
     }

     stickiness {
       type            = "lb_cookie"
       cookie_duration = 86400  # 24 hours
       enabled         = true
     }

     deregistration_delay = 30

     tags = merge(
       var.tags,
       {
         Name    = "${var.name_prefix}-ingress-v1-tg"
         Purpose = "ingress-target-group"
         Version = "v1"
       }
     )
   }

   # Target group for ingress cluster v2 (canary)
   resource "aws_lb_target_group" "ingress_v2" {
     count = var.enable_canary ? 1 : 0

     name_prefix = "ing-v2"
     port        = 30080
     protocol    = "HTTP"
     vpc_id      = var.vpc_id
     target_type = "instance"

     health_check {
       enabled             = true
       healthy_threshold   = 2
       unhealthy_threshold = 2
       timeout             = 5
       interval            = 30
       path                = var.health_check_path
       protocol            = "HTTP"
       matcher             = "200-399"
     }

     stickiness {
       type            = "lb_cookie"
       cookie_duration = 86400
       enabled         = true
     }

     deregistration_delay = 30

     tags = merge(
       var.tags,
       {
         Name    = "${var.name_prefix}-ingress-v2-tg"
         Purpose = "ingress-target-group"
         Version = "v2"
       }
     )
   }
   ```

3. **listeners.tf** - HTTP/HTTPS listeners with weighted routing:
   ```hcl
   # HTTP listener (redirect to HTTPS optional)
   resource "aws_lb_listener" "http" {
     load_balancer_arn = aws_lb.main.arn
     port              = "80"
     protocol          = "HTTP"

     default_action {
       type = "forward"

       forward {
         target_group {
           arn    = aws_lb_target_group.ingress_v1.arn
           weight = var.v1_weight
         }

         dynamic "target_group" {
           for_each = var.enable_canary ? [1] : []
           content {
             arn    = aws_lb_target_group.ingress_v2[0].arn
             weight = var.v2_weight
           }
         }

         stickiness {
           enabled  = true
           duration = 86400
         }
       }
     }
   }

   # HTTPS listener (if certificate provided)
   resource "aws_lb_listener" "https" {
     count = var.certificate_arn != "" ? 1 : 0

     load_balancer_arn = aws_lb.main.arn
     port              = "443"
     protocol          = "HTTPS"
     ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
     certificate_arn   = var.certificate_arn

     default_action {
       type = "forward"

       forward {
         target_group {
           arn    = aws_lb_target_group.ingress_v1.arn
           weight = var.v1_weight
         }

         dynamic "target_group" {
           for_each = var.enable_canary ? [1] : []
           content {
             arn    = aws_lb_target_group.ingress_v2[0].arn
             weight = var.v2_weight
           }
         }

         stickiness {
           enabled  = true
           duration = 86400
         }
       }
     }
   }
   ```

4. **target_attachments.tf** - Attach nodes to target groups:
   ```hcl
   # Data source to get ingress cluster v1 nodes
   data "aws_instances" "ingress_v1_nodes" {
     filter {
       name   = "tag:eks:cluster-name"
       values = [var.ingress_cluster_v1_name]
     }

     filter {
       name   = "instance-state-name"
       values = ["running"]
     }
   }

   # Attach v1 nodes to v1 target group
   resource "aws_lb_target_group_attachment" "ingress_v1" {
     for_each = toset(data.aws_instances.ingress_v1_nodes.ids)

     target_group_arn = aws_lb_target_group.ingress_v1.arn
     target_id        = each.value
     port             = 30080
   }

   # Data source for v2 nodes (if canary enabled)
   data "aws_instances" "ingress_v2_nodes" {
     count = var.enable_canary ? 1 : 0

     filter {
       name   = "tag:eks:cluster-name"
       values = [var.ingress_cluster_v2_name]
     }

     filter {
       name   = "instance-state-name"
       values = ["running"]
     }
   }

   # Attach v2 nodes to v2 target group
   resource "aws_lb_target_group_attachment" "ingress_v2" {
     for_each = var.enable_canary ? toset(data.aws_instances.ingress_v2_nodes[0].ids) : []

     target_group_arn = aws_lb_target_group.ingress_v2[0].arn
     target_id        = each.value
     port             = 30080
   }
   ```

**Deliverables**:
- ALB module with canary support
- Sticky sessions enabled
- Target group attachments
- Security group configuration

---

### Phase 7: Environment Configuration

**Duration**: 2-3 hours

**Objectives**:
- Create dev environment configuration
- Wire together all modules
- Define variables and outputs
- Setup provider configurations

**Environment Structure** (terraform/dev/):

1. **main.tf** - Root module composition:
   ```hcl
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
       ManagedBy   = "terraform"
       Repository  = "tf-kube-cilium-aws"

       # Cost Allocation
       CostCenter  = "engineering"
       Owner       = "infrastructure-team"

       # Lifecycle
       CreatedBy   = "terraform"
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
     kubernetes_version = var.kubernetes_version
     vpc_id             = var.vpc_id
     subnet_ids         = module.networking.worker_subnet_ids

     bootstrap_node_count = 2

     public_access_cidrs = var.public_access_cidrs

     tags = merge(local.common_tags, {
       ClusterType = "ingress"
       Version     = "v1"
     })
   }

   # Deploy Backend Cluster v1
   module "backend_cluster_v1" {
     source = "../modules/eks-cluster"

     cluster_name       = local.cluster_name_backend_v1
     kubernetes_version = var.kubernetes_version
     vpc_id             = var.vpc_id
     subnet_ids         = module.networking.worker_subnet_ids

     bootstrap_node_count = 2

     public_access_cidrs = var.public_access_cidrs

     tags = merge(local.common_tags, {
       ClusterType = "backend"
       Version     = "v1"
     })
   }

   # Cilium for Ingress Cluster v1
   module "cilium_ingress_v1" {
     source = "../modules/cilium"

     cluster_name    = local.cluster_name_ingress_v1
     cluster_id      = 1
     cilium_version  = var.cilium_version
     cluster_type    = "ingress"
     enable_hubble_ui = true

     depends_on = [module.ingress_cluster_v1]
   }

   # Cilium for Backend Cluster v1
   module "cilium_backend_v1" {
     source = "../modules/cilium"

     cluster_name    = local.cluster_name_backend_v1
     cluster_id      = 2
     cilium_version  = var.cilium_version
     cluster_type    = "backend"
     enable_hubble_ui = false

     depends_on = [module.backend_cluster_v1]
   }

   # Karpenter for Ingress Cluster v1
   module "karpenter_ingress_v1" {
     source = "../modules/karpenter"

     cluster_name                      = local.cluster_name_ingress_v1
     cluster_endpoint                  = module.ingress_cluster_v1.cluster_endpoint
     cluster_arn                       = module.ingress_cluster_v1.cluster_arn
     oidc_provider_arn                 = module.ingress_cluster_v1.oidc_provider_arn
     oidc_provider_url                 = module.ingress_cluster_v1.cluster_oidc_issuer_url
     node_role_arn                     = module.ingress_cluster_v1.node_role_arn
     node_role_name                    = module.ingress_cluster_v1.node_role_name
     cluster_certificate_authority_data = module.ingress_cluster_v1.cluster_certificate_authority_data

     karpenter_version = var.karpenter_version

     node_pool_cpu_limit    = "100"
     node_pool_memory_limit = "200Gi"

     tags = local.common_tags

     depends_on = [module.cilium_ingress_v1]
   }

   # Karpenter for Backend Cluster v1
   module "karpenter_backend_v1" {
     source = "../modules/karpenter"

     cluster_name                      = local.cluster_name_backend_v1
     cluster_endpoint                  = module.backend_cluster_v1.cluster_endpoint
     cluster_arn                       = module.backend_cluster_v1.cluster_arn
     oidc_provider_arn                 = module.backend_cluster_v1.oidc_provider_arn
     oidc_provider_url                 = module.backend_cluster_v1.cluster_oidc_issuer_url
     node_role_arn                     = module.backend_cluster_v1.node_role_arn
     node_role_name                    = module.backend_cluster_v1.node_role_name
     cluster_certificate_authority_data = module.backend_cluster_v1.cluster_certificate_authority_data

     karpenter_version = var.karpenter_version

     node_pool_cpu_limit    = "200"
     node_pool_memory_limit = "400Gi"

     tags = local.common_tags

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

     ingress_cluster_v1_name = local.cluster_name_ingress_v1

     enable_canary = false
     v1_weight     = 100
     v2_weight     = 0

     health_check_path = "/health"

     enable_deletion_protection = false

     tags = local.common_tags

     depends_on = [
       module.ingress_cluster_v1,
       module.cilium_ingress_v1,
     ]
   }
   ```

2. **variables.tf**:
   ```hcl
   variable "environment" {
     description = "Environment name"
     type        = string
     default     = "dev"
   }

   variable "aws_region" {
     description = "AWS region"
     type        = string
     default     = "us-east-1"
   }

   variable "aws_profile" {
     description = "AWS profile"
     type        = string
     default     = "adfs"
   }

   variable "vpc_id" {
     description = "VPC ID"
     type        = string
     default     = "vpc-0d27233cedf295a99"
   }

   variable "kubernetes_version" {
     description = "Kubernetes version"
     type        = string
     default     = "1.31"
   }

   variable "cilium_version" {
     description = "Cilium version"
     type        = string
     default     = "1.16.5"
   }

   variable "karpenter_version" {
     description = "Karpenter version"
     type        = string
     default     = "1.0.0"
   }

   variable "public_access_cidrs" {
     description = "CIDR blocks allowed to access cluster API"
     type        = list(string)
     default     = ["0.0.0.0/0"]  # Restrict in production
   }

   variable "allowed_cidr_blocks" {
     description = "CIDR blocks allowed to access ALB"
     type        = list(string)
     default     = ["75.188.88.158/32"]
   }
   ```

3. **outputs.tf**:
   ```hcl
   output "ingress_cluster_v1_name" {
     value = module.ingress_cluster_v1.cluster_id
   }

   output "ingress_cluster_v1_endpoint" {
     value = module.ingress_cluster_v1.cluster_endpoint
   }

   output "backend_cluster_v1_name" {
     value = module.backend_cluster_v1.cluster_id
   }

   output "backend_cluster_v1_endpoint" {
     value = module.backend_cluster_v1.cluster_endpoint
   }

   output "alb_dns_name" {
     value = module.alb.dns_name
   }

   output "alb_zone_id" {
     value = module.alb.zone_id
   }

   output "clustermesh_ingress_v1_hostname" {
     value = module.cilium_ingress_v1.clustermesh_service_hostname
   }

   output "clustermesh_backend_v1_hostname" {
     value = module.cilium_backend_v1.clustermesh_service_hostname
   }
   ```

4. **provider.tf**:
   ```hcl
   provider "aws" {
     region  = var.aws_region
     profile = var.aws_profile
   }

   provider "kubernetes" {
     alias = "ingress_v1"

     host                   = module.ingress_cluster_v1.cluster_endpoint
     cluster_ca_certificate = base64decode(module.ingress_cluster_v1.cluster_certificate_authority_data)

     exec {
       api_version = "client.authentication.k8s.io/v1beta1"
       command     = "aws"
       args = [
         "--profile", var.aws_profile,
         "eks",
         "get-token",
         "--cluster-name",
         module.ingress_cluster_v1.cluster_id,
         "--region",
         var.aws_region,
       ]
     }
   }

   provider "kubernetes" {
     alias = "backend_v1"

     host                   = module.backend_cluster_v1.cluster_endpoint
     cluster_ca_certificate = base64decode(module.backend_cluster_v1.cluster_certificate_authority_data)

     exec {
       api_version = "client.authentication.k8s.io/v1beta1"
       command     = "aws"
       args = [
         "--profile", var.aws_profile,
         "eks",
         "get-token",
         "--cluster-name",
         module.backend_cluster_v1.cluster_id,
         "--region",
         var.aws_region,
       ]
     }
   }

   provider "helm" {
     alias = "ingress_v1"

     kubernetes {
       host                   = module.ingress_cluster_v1.cluster_endpoint
       cluster_ca_certificate = base64decode(module.ingress_cluster_v1.cluster_certificate_authority_data)

       exec {
         api_version = "client.authentication.k8s.io/v1beta1"
         command     = "aws"
         args = [
           "--profile", var.aws_profile,
           "eks",
           "get-token",
           "--cluster-name",
           module.ingress_cluster_v1.cluster_id,
           "--region",
           var.aws_region,
         ]
       }
     }
   }

   provider "helm" {
     alias = "backend_v1"

     kubernetes {
       host                   = module.backend_cluster_v1.cluster_endpoint
       cluster_ca_certificate = base64decode(module.backend_cluster_v1.cluster_certificate_authority_data)

       exec {
         api_version = "client.authentication.k8s.io/v1beta1"
         command     = "aws"
         args = [
           "--profile", var.aws_profile,
           "eks",
           "get-token",
           "--cluster-name",
           module.backend_cluster_v1.cluster_id,
           "--region",
           var.aws_region,
         ]
       }
     }
   }

   provider "kubectl" {
     alias = "ingress_v1"

     host                   = module.ingress_cluster_v1.cluster_endpoint
     cluster_ca_certificate = base64decode(module.ingress_cluster_v1.cluster_certificate_authority_data)
     load_config_file       = false

     exec {
       api_version = "client.authentication.k8s.io/v1beta1"
       command     = "aws"
       args = [
         "--profile", var.aws_profile,
         "eks",
         "get-token",
         "--cluster-name",
         module.ingress_cluster_v1.cluster_id,
         "--region",
         var.aws_region,
       ]
     }
   }

   provider "kubectl" {
     alias = "backend_v1"

     host                   = module.backend_cluster_v1.cluster_endpoint
     cluster_ca_certificate = base64decode(module.backend_cluster_v1.cluster_certificate_authority_data)
     load_config_file       = false

     exec {
       api_version = "client.authentication.k8s.io/v1beta1"
       command     = "aws"
       args = [
         "--profile", var.aws_profile,
         "eks",
         "get-token",
         "--cluster-name",
         module.backend_cluster_v1.cluster_id,
         "--region",
         var.aws_region,
       ]
     }
   }
   ```

**Deliverables**:
- Complete environment configuration
- Multi-provider setup for multiple clusters
- Variables and outputs defined

---

### Phase 8: ClusterMesh Setup Scripts

**Duration**: 2-3 hours

**Objectives**:
- Create script to connect clusters via ClusterMesh
- Enable cross-cluster service discovery
- Verify ClusterMesh connectivity

**Scripts** (scripts/):

1. **setup-clustermesh.sh**:
   ```bash
   #!/bin/bash
   set -e

   # Setup ClusterMesh between all clusters
   # Usage: ./setup-clustermesh.sh

   export AWS_PROFILE=adfs
   export AWS_REGION=us-east-1

   # Get cluster names from Terraform
   INGRESS_CLUSTER=$(cd terraform/dev && terraform output -raw ingress_cluster_v1_name)
   BACKEND_CLUSTER=$(cd terraform/dev && terraform output -raw backend_cluster_v1_name)

   echo "Setting up ClusterMesh between:"
   echo "  - $INGRESS_CLUSTER"
   echo "  - $BACKEND_CLUSTER"

   # Update kubeconfig for both clusters
   aws eks update-kubeconfig --name $INGRESS_CLUSTER --alias ingress-v1
   aws eks update-kubeconfig --name $BACKEND_CLUSTER --alias backend-v1

   # Enable ClusterMesh on both clusters
   echo "Enabling ClusterMesh on ingress cluster..."
   cilium clustermesh enable --context ingress-v1

   echo "Enabling ClusterMesh on backend cluster..."
   cilium clustermesh enable --context backend-v1

   # Wait for ClusterMesh to be ready
   echo "Waiting for ClusterMesh to be ready..."
   cilium clustermesh status --context ingress-v1 --wait
   cilium clustermesh status --context backend-v1 --wait

   # Connect the clusters
   echo "Connecting clusters..."
   cilium clustermesh connect --context ingress-v1 --destination-context backend-v1

   # Verify connectivity
   echo "Verifying ClusterMesh connectivity..."
   cilium clustermesh status --context ingress-v1
   cilium clustermesh status --context backend-v1

   echo "ClusterMesh setup complete!"
   ```

2. **verify-clustermesh.sh**:
   ```bash
   #!/bin/bash
   set -e

   export AWS_PROFILE=adfs
   export AWS_REGION=us-east-1

   INGRESS_CLUSTER=$(cd terraform/dev && terraform output -raw ingress_cluster_v1_name)
   BACKEND_CLUSTER=$(cd terraform/dev && terraform output -raw backend_cluster_v1_name)

   echo "Verifying ClusterMesh connectivity..."

   echo -e "\n=== Ingress Cluster ClusterMesh Status ==="
   kubectl --context ingress-v1 -n kube-system exec -it ds/cilium -- cilium-dbg status --verbose

   echo -e "\n=== Backend Cluster ClusterMesh Status ==="
   kubectl --context backend-v1 -n kube-system exec -it ds/cilium -- cilium-dbg status --verbose

   echo -e "\n=== ClusterMesh Connection Status ==="
   cilium clustermesh status --context ingress-v1
   cilium clustermesh status --context backend-v1
   ```

**Deliverables**:
- ClusterMesh setup automation
- Verification scripts

---

### Phase 9: Application Deployment

**Duration**: 2-3 hours

**Objectives**:
- Create sample application manifests
- Deploy test applications
- Verify cross-cluster connectivity
- Test ALB routing

**Manifests** (manifests/):

1. **backend-app.yaml**:
   ```yaml
   apiVersion: apps/v1
   kind: Deployment
   metadata:
     name: backend-app-v1
     namespace: default
   spec:
     replicas: 3
     selector:
       matchLabels:
         app: backend-app
         version: v1
     template:
       metadata:
         labels:
           app: backend-app
           version: v1
       spec:
         containers:
         - name: app
           image: hashicorp/http-echo
           args:
           - "-text=Backend App v1"
           - "-listen=:8080"
           ports:
           - containerPort: 8080
   ---
   apiVersion: v1
   kind: Service
   metadata:
     name: backend-app
     namespace: default
     annotations:
       service.cilium.io/global: "true"
   spec:
     type: ClusterIP
     selector:
       app: backend-app
     ports:
     - port: 80
       targetPort: 8080
     sessionAffinity: ClientIP
     sessionAffinityConfig:
       clientIP:
         timeoutSeconds: 3600
   ```

2. **ingress-nginx.yaml**:
   ```yaml
   apiVersion: apps/v1
   kind: Deployment
   metadata:
     name: nginx-ingress
     namespace: default
   spec:
     replicas: 2
     selector:
       matchLabels:
         app: nginx-ingress
     template:
       metadata:
         labels:
           app: nginx-ingress
       spec:
         containers:
         - name: nginx
           image: nginx:alpine
           ports:
           - containerPort: 80
           volumeMounts:
           - name: config
             mountPath: /etc/nginx/conf.d
         volumes:
         - name: config
           configMap:
             name: nginx-config
   ---
   apiVersion: v1
   kind: Service
   metadata:
     name: nginx-ingress
     namespace: default
   spec:
     type: NodePort
     selector:
       app: nginx-ingress
     ports:
     - port: 80
       targetPort: 80
       nodePort: 30080
   ---
   apiVersion: v1
   kind: ConfigMap
   metadata:
     name: nginx-config
     namespace: default
   data:
     default.conf: |
       upstream backend {
         server backend-app.default.svc.cluster.local:80;
       }

       server {
         listen 80;

         location /health {
           access_log off;
           return 200 "healthy\n";
         }

         location / {
           proxy_pass http://backend;
           proxy_set_header Host $host;
           proxy_set_header X-Real-IP $remote_addr;
         }
       }
   ```

**Deliverables**:
- Sample application manifests
- Nginx ingress configuration
- Deployment scripts

---

### Phase 10: Canary Deployment Automation

**Duration**: 2-3 hours

**Objectives**:
- Create scripts to adjust ALB weights
- Automate canary rollout process
- Add monitoring and rollback capabilities

**Scripts** (scripts/):

1. **adjust-alb-canary.sh**:
   ```bash
   #!/bin/bash
   set -e

   # Adjust ALB canary weights
   # Usage: ./adjust-alb-canary.sh <v2_weight>

   if [ $# -ne 1 ]; then
     echo "Usage: $0 <v2_weight>"
     echo "Example: $0 10  # Route 10% to v2, 90% to v1"
     exit 1
   fi

   V2_WEIGHT=$1
   V1_WEIGHT=$((100 - V2_WEIGHT))

   export AWS_PROFILE=adfs
   export AWS_REGION=us-east-1

   echo "Adjusting ALB weights: v1=${V1_WEIGHT}%, v2=${V2_WEIGHT}%"

   cd terraform/dev

   # Update variables
   terraform apply \
     -var="enable_canary=true" \
     -var="v1_weight=${V1_WEIGHT}" \
     -var="v2_weight=${V2_WEIGHT}" \
     -auto-approve

   echo "ALB weights updated successfully"
   echo "Current distribution: v1=${V1_WEIGHT}%, v2=${V2_WEIGHT}%"
   ```

2. **deploy-ingress-v2.sh**:
   ```bash
   #!/bin/bash
   set -e

   # Deploy ingress cluster v2 for canary
   # Usage: ./deploy-ingress-v2.sh

   export AWS_PROFILE=adfs
   export AWS_REGION=us-east-1

   echo "Deploying ingress cluster v2..."

   cd terraform/dev

   # Add v2 cluster to configuration
   terraform apply \
     -var="deploy_ingress_v2=true" \
     -var="enable_canary=true" \
     -var="v2_weight=0" \
     -auto-approve

   echo "Ingress cluster v2 deployed"
   echo "Configuring ClusterMesh..."

   cd ../../scripts
   ./setup-clustermesh-v2.sh

   echo "Deployment complete. Ready to start canary with:"
   echo "  ./adjust-alb-canary.sh 10"
   ```

**Deliverables**:
- Canary weight adjustment script
- Ingress v2 deployment script
- Rollback procedures

---

## Deployment Timeline

### Week 1: Foundation
- Day 1-2: Phase 1-2 (Terraform setup, foundational infrastructure)
- Day 3-4: Phase 3 (EKS cluster module)
- Day 5: Phase 4 (Karpenter module)

### Week 2: Core Infrastructure
- Day 1-2: Phase 5 (Cilium module)
- Day 3: Phase 6 (ALB module)
- Day 4-5: Phase 7 (Environment configuration)

### Week 3: Integration and Testing
- Day 1: Phase 8 (ClusterMesh setup)
- Day 2: Phase 9 (Application deployment)
- Day 3: Phase 10 (Canary automation)
- Day 4-5: Testing and documentation

## Key Terraform Commands

### Initial Deployment
```bash
cd terraform/dev

# Initialize
terraform init

# Plan
terraform plan -out=tfplan

# Apply
terraform apply tfplan

# Get outputs
terraform output
```

### Canary Deployment
```bash
# Deploy v2 cluster
./scripts/deploy-ingress-v2.sh

# Start canary (10%)
./scripts/adjust-alb-canary.sh 10

# Increase gradually
./scripts/adjust-alb-canary.sh 20
./scripts/adjust-alb-canary.sh 50
./scripts/adjust-alb-canary.sh 100

# Complete migration
./scripts/remove-ingress-v1.sh
```

### Destroy
```bash
cd terraform/dev

# Destroy all resources
terraform destroy -auto-approve
```

## Critical Considerations

### 1. State Management
- Local state file stored in `terraform/dev/terraform.tfstate`
- **IMPORTANT**: Add `*.tfstate*` to `.gitignore` to avoid committing state
- Consider migrating to S3 backend for team collaboration later

### 2. Resource Tagging
- **All resources must be tagged** with common tags defined in `locals.common_tags`
- Use `merge()` function to combine common tags with resource-specific tags
- Distinguish between Terraform-managed (`ManagedBy=terraform`) and manually created resources (`ManagedBy=manual`)
- EC2 instances created by Karpenter should have `ManagedBy=karpenter`
- Include required tags: `Project`, `Environment`, `ManagedBy`, `Name`
- Tag existing VPC, subnets, and IGW manually before running Terraform
- Use tags for cost tracking, resource inventory, and lifecycle management

### 3. Provider Configuration
- Use provider aliases for multiple clusters
- Properly configure authentication
- Handle provider dependencies

### 4. Cluster Ordering
- Deploy clusters before Cilium
- Deploy Cilium before Karpenter
- Setup ClusterMesh after all clusters ready

### 5. Security
- Restrict ALB access to specific IPs
- Use private subnets for nodes (if NAT available)
- Enable cluster logging
- Use IRSA for pod permissions

### 6. Cost Optimization
- Use Spot instances via Karpenter (80%)
- Enable Karpenter consolidation
- Set appropriate node pool limits
- Monitor and right-size resources

### 7. Monitoring
- CloudWatch for AWS resources
- Hubble UI for Cilium observability
- ALB access logs
- Container Insights for EKS

## Testing Strategy

### 1. Unit Tests
- Validate Terraform syntax: `terraform validate`
- Check formatting: `terraform fmt -check`
- Security scanning: `tfsec .`

### 2. Integration Tests
- Cluster connectivity
- ClusterMesh status
- ALB health checks
- Cross-cluster service discovery

### 3. Canary Tests
- Traffic distribution accuracy
- Session affinity validation
- Rollback procedures
- Zero-downtime verification

## Maintenance

### Regular Tasks
- Update Kubernetes versions
- Update Cilium versions
- Update Karpenter versions
- Rotate certificates
- Review security groups
- Clean up unused resources

### Monitoring Alerts
- Cluster health
- Node scaling events
- ALB target health
- ClusterMesh connectivity
- Karpenter provisioning failures

## Rollback Procedures

### ALB Canary Rollback
```bash
# Immediate rollback to v1
./scripts/adjust-alb-canary.sh 0  # 0% to v2, 100% to v1
```

### Cluster Rollback
```bash
# Remove v2 cluster
terraform destroy -target=module.ingress_cluster_v2

# Ensure ALB points only to v1
terraform apply -var="enable_canary=false"
```

## Success Criteria

- [ ] All clusters deployed successfully
- [ ] Cilium ClusterMesh connected
- [ ] Karpenter provisioning nodes
- [ ] ALB routing traffic correctly
- [ ] Sticky sessions working
- [ ] Cross-cluster service discovery functional
- [ ] Canary deployment workflow tested
- [ ] Rollback procedures validated
- [ ] Documentation complete
- [ ] Cost optimization implemented

## Next Steps

After completing the initial implementation:
1. Migrate to remote state (S3 + DynamoDB) for team collaboration
2. Setup CI/CD pipeline for infrastructure
3. Implement GitOps for application deployment
4. Add advanced monitoring and alerting
5. Setup backup and disaster recovery
6. Implement advanced traffic management
7. Add service mesh observability
8. Implement automated canary analysis

---

**Document Version**: 2.0
**Last Updated**: 2025-10-21
**Changes**: Updated for single dev environment with local state storage
**Author**: Infrastructure Team
