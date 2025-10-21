variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_id" {
  description = "Unique ID for the cluster (used by Cilium ClusterMesh)"
  type        = number
}

variable "cluster_type" {
  description = "Type of cluster (ingress or backend)"
  type        = string
  validation {
    condition     = contains(["ingress", "backend"], var.cluster_type)
    error_message = "cluster_type must be either 'ingress' or 'backend'"
  }
}

variable "cilium_version" {
  description = "Cilium Helm chart version"
  type        = string
  default     = "1.16.5"
}

variable "enable_hubble_ui" {
  description = "Enable Hubble UI"
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}
