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
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile

  default_tags {
    tags = local.common_tags
  }
}

# Provider configurations for Kubernetes and Helm will be added after clusters are created
# These are needed for Cilium and Karpenter installations
# Uncomment these blocks after the EKS clusters are deployed

/*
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
*/
