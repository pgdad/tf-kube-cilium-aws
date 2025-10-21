# Cilium Helm installation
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

      # Chained CNI mode - Cilium runs alongside AWS VPC CNI
      # AWS VPC CNI handles IP address management (IPAM)
      # Cilium provides network policies, observability, and service mesh
      cni = {
        chainingMode = "aws-cni"
        exclusive    = false
      }

      # Use delegated IPAM mode (AWS VPC CNI manages IPs)
      ipam = {
        mode = "delegated-plugin"
      }

      # Keep kube-proxy for service routing (VPC CNI integration)
      kubeProxyReplacement = false

      # Disable ENI mode (AWS VPC CNI handles ENI management)
      eni = {
        enabled = false
      }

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
            type     = var.cluster_type == "ingress" ? "NodePort" : "ClusterIP"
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

  # Wait for Cilium to be ready
  wait          = true
  wait_for_jobs = true
  timeout       = 600
}

# Data source to get the NLB created by Cilium for ClusterMesh
data "kubernetes_service" "clustermesh" {
  metadata {
    name      = "clustermesh-apiserver"
    namespace = "kube-system"
  }

  depends_on = [helm_release.cilium]
}
