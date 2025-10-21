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

      # Cilium as primary CNI with AWS ENI integration
      cni = {
        exclusive = true
      }

      # Use ENI mode for AWS integration
      eni = {
        enabled = true
      }

      # AWS ENI IPAM mode
      ipam = {
        mode = "eni"
      }

      # Use native routing (no tunneling) for ENI mode
      routingMode = "native"

      # Explicitly disable tunneling (required for ENI mode)
      tunnelProtocol = ""

      # Disable masquerading (AWS VPC handles this)
      enableIPv4Masquerade = false

      # Keep kube-proxy for service routing
      kubeProxyReplacement = false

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
            # nodePort will be set using the set block below to preserve integer type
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

  # Set nodePort as integer for ingress cluster (bypasses yamlencode string conversion)
  dynamic "set" {
    for_each = var.cluster_type == "ingress" ? [1] : []
    content {
      name  = "hubble.ui.service.nodePort"
      value = 30081
      type  = "auto"
    }
  }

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
