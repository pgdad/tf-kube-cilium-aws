output "cilium_release_status" {
  description = "Status of Cilium Helm release"
  value       = helm_release.cilium.status
}

output "clustermesh_service_hostname" {
  description = "ClusterMesh API server NLB hostname"
  value       = try(data.kubernetes_service.clustermesh.status[0].load_balancer[0].ingress[0].hostname, "")
}

output "clustermesh_service_ip" {
  description = "ClusterMesh API server NLB IP"
  value       = try(data.kubernetes_service.clustermesh.status[0].load_balancer[0].ingress[0].ip, "")
}
