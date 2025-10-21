# Multi-Cluster EKS with Cilium and Karpenter - Terraform Implementation

This directory contains Terraform modules and configurations for deploying a multi-cluster EKS architecture with Cilium networking and Karpenter node provisioning.

## Architecture

- **Ingress Cluster v1**: Handles external traffic, runs ingress controllers
- **Backend Cluster v1**: Runs application workloads
- **Cilium**: CNI with ClusterMesh for cross-cluster networking
- **Karpenter**: Just-in-time node provisioning with spot instances
- **ALB**: Application Load Balancer for external traffic with canary deployment support

## Prerequisites

1. AWS CLI configured with `adfs` profile
2. Terraform >= 1.5.0
3. kubectl >= 1.28
4. Helm >= 3.12
5. Cilium CLI (for ClusterMesh setup)

## Deployment Steps

### Phase 1: Deploy EKS Clusters

1. Navigate to the dev directory:
   ```bash
   cd terraform/dev
   ```

2. Initialize Terraform:
   ```bash
   terraform init
   ```

3. Review the plan:
   ```bash
   terraform plan
   ```

4. Deploy the clusters:
   ```bash
   terraform apply
   ```

   This will create:
   - Two EKS clusters (ingress-v1 and backend-v1)
   - Bootstrap managed node groups (t3.medium instances)
   - Security groups and IAM roles
   - SQS queues for Karpenter spot interruption handling

5. Update kubeconfig for both clusters:
   ```bash
   aws eks update-kubeconfig --name dev-ingress-v1 --region us-east-1 --profile adfs --alias ingress-v1
   aws eks update-kubeconfig --name dev-backend-v1 --region us-east-1 --profile adfs --alias backend-v1
   ```

### Phase 2: Install Cilium and Karpenter

After the clusters are ready, uncomment the Cilium, Karpenter, and ALB module blocks in `main.tf` and the provider configurations in `provider.tf`.

1. Edit `provider.tf` and uncomment the Kubernetes and Helm provider blocks

2. Edit `main.tf` and uncomment the Cilium, Karpenter, and ALB module blocks

3. Apply the changes:
   ```bash
   terraform apply
   ```

   This will:
   - Install Cilium on both clusters
   - Install Karpenter on both clusters
   - Create the Application Load Balancer
   - Setup ClusterMesh NLBs

### Phase 3: Setup ClusterMesh

Use the Cilium CLI to connect the clusters:

```bash
cd ../scripts
./setup-clustermesh.sh
```

### Phase 4: Deploy Karpenter NodePools

After Cilium is installed, deploy the NodePool and EC2NodeClass CRDs for Karpenter to start provisioning nodes.

Example NodePool configuration is provided in the implementation plan.

## Directory Structure

```
terraform/
├── dev/                      # Dev environment configuration
│   ├── main.tf              # Module composition
│   ├── provider.tf          # Provider configurations
│   ├── variables.tf         # Input variables
│   └── outputs.tf           # Outputs
├── modules/                  # Reusable modules
│   ├── networking/          # VPC discovery
│   ├── eks-cluster/         # EKS cluster with BYOCNI
│   ├── karpenter/           # Karpenter installation
│   ├── cilium/              # Cilium installation
│   └── alb/                 # Application Load Balancer
└── scripts/                  # Helper scripts
```

## Important Notes

### Two-Phase Deployment

Due to circular dependencies between cluster creation and Helm/Kubernetes providers, deployment happens in two phases:

1. **Phase 1**: Create EKS clusters and IAM infrastructure
2. **Phase 2**: Install Cilium, Karpenter, and ALB (requires clusters to exist)

### Resource Tagging

All resources are tagged with:
- `Project=eks-multi-cluster`
- `Environment=dev`
- `ManagedBy=terraform`
- Additional resource-specific tags

### State Management

Terraform state is stored locally in `terraform/dev/terraform.tfstate`. Do not commit this file to git.

For team collaboration, consider migrating to S3 backend as described in the implementation plan.

## Cleanup

To destroy all resources:

```bash
cd terraform/dev
terraform destroy
```

**Note**: Destroy Karpenter-provisioned nodes first to avoid orphaned resources.

## Cost Optimization

- Bootstrap nodes: t3.medium on-demand (minimal cost)
- Karpenter nodes: Mix of spot (80%) and on-demand (20%) instances
- Instance families: t3, t3a, m6a, m7a, c6i, c7i
- Automatic node consolidation and right-sizing

## Troubleshooting

### Cluster not ready
Check cluster status:
```bash
aws eks describe-cluster --name dev-ingress-v1 --profile adfs --region us-east-1
```

### Cilium installation fails
Verify bootstrap nodes are ready:
```bash
kubectl get nodes --context ingress-v1
```

### Karpenter not provisioning nodes
Check Karpenter logs:
```bash
kubectl logs -n karpenter -l app.kubernetes.io/name=karpenter --context ingress-v1
```

## References

- [Implementation Plan](../docs/TERRAFORM_IMPLEMENTATION_PLAN.md)
- [Architecture Documentation](../docs/ARCHITECTURE.md)
- [Cilium Documentation](https://docs.cilium.io/)
- [Karpenter Documentation](https://karpenter.sh/)
