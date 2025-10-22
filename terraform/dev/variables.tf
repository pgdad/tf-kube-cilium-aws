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
  default     = "1.33"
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
  default     = ["0.0.0.0/0"]
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to access ALB"
  type        = list(string)
  default     = ["75.188.88.158/32"]
}

variable "allowed_external_cidrs" {
  description = "CIDR blocks allowed to access LoadBalancer NodePorts from external sources"
  type        = list(string)
  default     = ["75.188.88.158/32"]
}

variable "bootstrap_node_count" {
  description = "Number of bootstrap nodes for each cluster"
  type        = number
  default     = 2
}

variable "enable_canary" {
  description = "Enable canary deployment with second ingress cluster"
  type        = bool
  default     = false
}

variable "v1_weight" {
  description = "Traffic weight for ingress cluster v1 (0-100)"
  type        = number
  default     = 100
}

variable "v2_weight" {
  description = "Traffic weight for ingress cluster v2 (0-100)"
  type        = number
  default     = 0
}
