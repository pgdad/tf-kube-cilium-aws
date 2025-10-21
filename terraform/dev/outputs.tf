output "ingress_cluster_v1_name" {
  description = "Ingress cluster v1 name"
  value       = module.ingress_cluster_v1.cluster_id
}

output "ingress_cluster_v1_endpoint" {
  description = "Ingress cluster v1 endpoint"
  value       = module.ingress_cluster_v1.cluster_endpoint
}

output "ingress_cluster_v1_ca_data" {
  description = "Ingress cluster v1 CA certificate data"
  value       = module.ingress_cluster_v1.cluster_certificate_authority_data
  sensitive   = true
}

output "backend_cluster_v1_name" {
  description = "Backend cluster v1 name"
  value       = module.backend_cluster_v1.cluster_id
}

output "backend_cluster_v1_endpoint" {
  description = "Backend cluster v1 endpoint"
  value       = module.backend_cluster_v1.cluster_endpoint
}

output "backend_cluster_v1_ca_data" {
  description = "Backend cluster v1 CA certificate data"
  value       = module.backend_cluster_v1.cluster_certificate_authority_data
  sensitive   = true
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.networking.vpc_id
}

output "worker_subnet_ids" {
  description = "Worker subnet IDs"
  value       = module.networking.worker_subnet_ids
}
