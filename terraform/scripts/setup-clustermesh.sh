#!/bin/bash
set -e

# Setup ClusterMesh between all clusters
# This script connects the ingress and backend clusters via Cilium ClusterMesh

export AWS_PROFILE=adfs
export AWS_REGION=us-east-1

echo "=== ClusterMesh Setup Script ==="
echo ""

# Get cluster names from Terraform
cd "$(dirname "$0")/../dev"

echo "Getting cluster names from Terraform outputs..."
INGRESS_CLUSTER=$(terraform output -raw ingress_cluster_v1_name 2>/dev/null || echo "dev-ingress-v1")
BACKEND_CLUSTER=$(terraform output -raw backend_cluster_v1_name 2>/dev/null || echo "dev-backend-v1")

echo "Clusters to connect:"
echo "  - Ingress: $INGRESS_CLUSTER"
echo "  - Backend: $BACKEND_CLUSTER"
echo ""

# Update kubeconfig for both clusters
echo "Updating kubeconfig for clusters..."
aws eks update-kubeconfig --name $INGRESS_CLUSTER --region $AWS_REGION --profile $AWS_PROFILE --alias ingress-v1
aws eks update-kubeconfig --name $BACKEND_CLUSTER --region $AWS_REGION --profile $AWS_PROFILE --alias backend-v1

echo "Kubeconfig updated successfully"
echo ""

# Check if Cilium CLI is installed
if ! command -v cilium &> /dev/null; then
    echo "ERROR: Cilium CLI is not installed."
    echo "Please install it from: https://docs.cilium.io/en/stable/gettingstarted/k8s-install-default/#install-the-cilium-cli"
    exit 1
fi

echo "Checking Cilium installation on ingress cluster..."
kubectl get pods -n kube-system -l k8s-app=cilium --context ingress-v1 || {
    echo "ERROR: Cilium is not installed on ingress cluster"
    echo "Please install Cilium first by uncommenting the modules in main.tf and running terraform apply"
    exit 1
}

echo "Checking Cilium installation on backend cluster..."
kubectl get pods -n kube-system -l k8s-app=cilium --context backend-v1 || {
    echo "ERROR: Cilium is not installed on backend cluster"
    echo "Please install Cilium first by uncommenting the modules in main.tf and running terraform apply"
    exit 1
}

echo ""
echo "=== Enabling ClusterMesh on ingress cluster ==="
cilium clustermesh enable --context ingress-v1

echo ""
echo "=== Enabling ClusterMesh on backend cluster ==="
cilium clustermesh enable --context backend-v1

echo ""
echo "=== Waiting for ClusterMesh to be ready ==="
echo "Waiting for ingress cluster..."
cilium clustermesh status --context ingress-v1 --wait

echo "Waiting for backend cluster..."
cilium clustermesh status --context backend-v1 --wait

echo ""
echo "=== Connecting clusters ==="
cilium clustermesh connect --context ingress-v1 --destination-context backend-v1

echo ""
echo "=== Verifying ClusterMesh connectivity ==="
echo ""
echo "Ingress Cluster ClusterMesh Status:"
cilium clustermesh status --context ingress-v1

echo ""
echo "Backend Cluster ClusterMesh Status:"
cilium clustermesh status --context backend-v1

echo ""
echo "=== ClusterMesh setup complete! ==="
echo ""
echo "Your clusters are now connected via ClusterMesh."
echo "Services can be shared across clusters by adding the annotation:"
echo "  service.cilium.io/global: \"true\""
echo ""
echo "To verify connectivity, you can deploy test services and check endpoints."
