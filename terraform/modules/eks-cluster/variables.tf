variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_type" {
  description = "Type of cluster (ingress or backend)"
  type        = string
  validation {
    condition     = contains(["ingress", "backend"], var.cluster_type)
    error_message = "cluster_type must be either 'ingress' or 'backend'"
  }
}

variable "kubernetes_version" {
  description = "Kubernetes version"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "subnet_ids" {
  description = "List of subnet IDs"
  type        = list(string)
}

variable "public_access_cidrs" {
  description = "CIDR blocks allowed to access cluster API"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "bootstrap_node_count" {
  description = "Number of bootstrap nodes"
  type        = number
  default     = 2
}

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}

variable "pod_identity_agent_version" {
  description = "Version of the EKS Pod Identity Agent addon"
  type        = string
  default     = "v1.3.4-eksbuild.1"
}

variable "vpc_cni_addon_version" {
  description = "Version of the AWS VPC CNI addon"
  type        = string
  default     = "v1.20.4-eksbuild.1"
}

variable "allowed_external_cidrs" {
  description = "CIDR blocks allowed to access LoadBalancer NodePorts from external sources"
  type        = list(string)
  default     = []
}
