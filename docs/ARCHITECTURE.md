# Multi-Cluster EKS Architecture with Canary Deployments

## Overview

This architecture implements a production-grade, multi-cluster EKS deployment with:
- **ALB-based canary deployments** for ingress cluster upgrades
- **Cilium-based canary deployments** for backend application versions
- **Session affinity** at both ALB and Cilium levels
- **Karpenter** for efficient node provisioning with spot and on-demand instances
- **ClusterMesh** for cross-cluster service discovery

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                          Internet                                    │
└─────────────────────────────────────────────────────────────────────┘
                                │
                                ▼
┌─────────────────────────────────────────────────────────────────────┐
│              Application Load Balancer (ALB)                         │
│              - Sticky sessions enabled (AWSALBTG cookie)             │
│              - Weighted target groups for canary                     │
├─────────────────────────────────────────────────────────────────────┤
│   Target Group v1 (90%)            Target Group v2 (10%)             │
│   ├─ NodePort 30080                ├─ NodePort 30080                │
└───┼────────────────────────────────┼─────────────────────────────────┘
    │                                │
    ▼                                ▼
┌───────────────────────┐    ┌───────────────────────┐
│ Ingress Cluster v1    │    │ Ingress Cluster v2    │
│ - EKS 1.33            │    │ - EKS 1.34 (new)      │
│ - Karpenter           │    │ - Karpenter           │
│ - Cilium 1.18         │    │ - Cilium 1.18         │
│ - ClusterMesh         │    │ - ClusterMesh         │
│ - Spot/On-Demand      │    │ - Spot/On-Demand      │
└───────┬───────────────┘    └───────┬───────────────┘
        │                            │
        │    ClusterMesh Sync        │
        └────────────┬───────────────┘
                     │
                     ▼
        ┌────────────────────────────┐
        │   ClusterMesh API Servers  │
        │   - Internal NLB per cluster│
        │   - Endpoint synchronization│
        └────────────────────────────┘
                     │
                     ▼
        ┌────────────────────────────┐
        │   Backend Cluster          │
        │   - EKS 1.33               │
        │   - Karpenter              │
        │   - Cilium 1.18            │
        │   - Spot/On-Demand         │
        │                            │
        │   Applications:            │
        │   ├─ backend-app-v1 (90%)  │
        │   └─ backend-app-v2 (10%)  │
        │                            │
        │   Cilium Session Affinity: │
        │   - Service topology aware │
        │   - Cookie-based stickiness│
        └────────────────────────────┘
```

## Components

### 1. Application Load Balancer (ALB)

**Purpose**: External traffic entry point with ingress cluster canary support

**Features**:
- **Sticky Sessions**: AWSALBTG cookie for session persistence
- **Weighted Target Groups**: Gradual traffic migration (90/10, 80/20, etc.)
- **Health Checks**: Ensures traffic only to healthy clusters
- **Independent Stack**: Can update without touching clusters

**Use Cases**:
- Kubernetes version upgrades (1.33 → 1.34)
- Cilium version upgrades
- Infrastructure changes (instance types, Karpenter config)
- Testing new ingress cluster configurations

**Session Behavior**:
```
User Session 1 (existing):
  Cookie: AWSALBTG=v1-hash
  Always routes to: Ingress Cluster v1

User Session 2 (new, during 90/10 canary):
  No cookie → 10% chance to v2
  If routed to v2 → Cookie: AWSALBTG=v2-hash
  Subsequent requests → Always v2
```

### 2. Ingress Clusters

**Purpose**: API gateway and traffic routing layer

**Count**: 1 active + 1 optional canary during upgrades

**Node Provisioning**:
- Bootstrap nodes: Managed node group with t3.medium instances
- Additional capacity: Karpenter with spot (80% preference) and on-demand instances
- Wide instance type selection for Karpenter (t3, t3a families, plus generation 6+ like m6a, m7a, c6i, c7i)
- Automatic scaling based on pending pods

**Applications**:
- Nginx ingress gateway
- Hubble UI (Cilium observability)
- Test applications

**Canary Strategy**: ALB-weighted routing
- Deploy new cluster alongside existing
- ALB splits traffic with session affinity
- Gradual weight adjustment
- Safe to rollback via ALB weights

### 3. Backend Cluster

**Purpose**: Microservices and business logic

**Count**: 1 cluster (multiple versions deployed within)

**Node Provisioning**: Karpenter with same configuration as ingress

**Applications**: Multiple versions deployed simultaneously
- backend-app-v1 (stable)
- backend-app-v2 (canary)

**Canary Strategy**: Cilium service mesh routing
- Both versions deployed as separate Deployments
- Both registered as ClusterMesh global services
- Cilium handles weighted load balancing
- Session affinity via service topology

### 4. Cilium + ClusterMesh

**Purpose**: Cross-cluster networking and service discovery

**Features**:
- **ClusterMesh**: Unified service mesh across all clusters
- **Global Services**: Services discoverable from any cluster
- **Session Affinity**: Topology-aware routing with stickiness
- **eBPF Dataplane**: High-performance networking
- **kube-proxy replacement**: Cilium handles all service routing

**Session Affinity Configuration**:
```yaml
apiVersion: v1
kind: Service
metadata:
  name: backend-app
  annotations:
    service.cilium.io/global: "true"
    service.cilium.io/topology-aware-hints: "auto"
spec:
  sessionAffinity: none
  sessionAffinityConfig:
    clientIP:
      timeoutSeconds: 3600  # 1 hour
```

### 5. Karpenter

**Purpose**: Just-in-time node provisioning

**Configuration**:
```yaml
NodePool:
  requirements:
    - key: karpenter.sh/capacity-type
      operator: In
      values: ["spot", "on-demand"]
    - key: kubernetes.io/arch
      operator: In
      values: ["amd64"]
    - key: karpenter.k8s.aws/instance-family
      operator: In
      values: ["t3", "t3a"]
    - key: karpenter.k8s.aws/instance-generation
      operator: Gt
      values: ["5"]
```

**Benefits**:
- Cost optimization (80% spot usage)
- Fast scaling (seconds vs minutes)
- Right-sizing (matches workload requirements)
- Automatic consolidation

## Canary Deployment Strategies

### Strategy 1: Ingress Cluster Canary (ALB-based)

**Scenario**: Upgrade Kubernetes from 1.33 to 1.34

**Steps**:
1. Deploy new ingress-cluster-v2 with EKS 1.34
2. Install Cilium and join to ClusterMesh
3. Deploy applications to v2
4. Update ALB to add v2 target group (weight: 10)
5. Monitor v2 health and errors
6. Gradually increase v2 weight: 10→20→50→80→100
7. Delete ingress-cluster-v1

**Timeline**: 1-3 days (based on session expiry)

**Session Handling**:
- Existing users stay on v1 (cookie-locked)
- New users get v2 based on current weight
- All sessions preserved during migration

### Strategy 2: Backend Application Canary (Cilium-based)

**Scenario**: Deploy new backend application version

**Steps**:
1. Deploy backend-app-v2 to existing backend cluster
2. Create separate Service with global annotation
3. Update ingress app to use weighted upstream:
   ```nginx
   upstream backend_canary {
       server backend-app-v1.svc:80 weight=90;
       server backend-app-v2.svc:80 weight=10;
   }
   ```
4. Monitor v2 metrics and errors
5. Gradually increase v2 weight
6. Delete v1 deployment when complete

**Timeline**: Hours to days

**Session Handling**:
- Cilium maintains session affinity via Cookie
- Existing sessions stay on assigned version
- New sessions distributed per current weights

### Strategy 3: Backend Cluster Canary (Future)

**Scenario**: Upgrade backend cluster infrastructure

**Steps**:
1. Deploy backend-cluster-v2
2. Join to ClusterMesh
3. Deploy application to v2
4. Cilium automatically load balances across both clusters
5. Monitor and validate
6. Drain and delete v1 cluster

**Note**: Not implemented in initial version

## Network Architecture

### VPC Configuration

**VPC**: Default VPC (existing)
- CIDR: 172.31.0.0/16
- Internet Gateway: Existing
- NAT Gateway: None (not needed)

**Subnets**: Use existing default subnets
- Public subnets in multiple AZs
- Pods use Cilium in ENI mode (BYOCNI - Bring Your Own CNI)

**Security Groups**:
```
ALB Security Group:
  Ingress: 75.188.88.158/32:80, 75.188.88.158/32:443
  Egress: Node SG:30080

Node Security Group:
  Ingress: ALB SG:30080, Node SG:all, Cluster SG:all
  Egress: 0.0.0.0/0:all

Cluster Security Group:
  Ingress: Node SG:443
  Egress: Node SG:all
```

### ClusterMesh Networking

**Internal NLBs**: One per cluster
- Type: Network Load Balancer
- Scheme: Internal
- Purpose: ClusterMesh API server endpoint
- Ports: 2379 (etcd), 4240 (health)

**Cross-Cluster Communication**:
- All clusters in same VPC (no VPC peering needed)
- Security groups allow cluster-to-cluster traffic
- Cilium manages service discovery and routing

## File Structure

```
kube-cilium-aws/
├── templates/
│   ├── eks-ingress-cluster-byocni.yaml      # Ingress cluster with Cilium BYOCNI
│   ├── eks-backend-cluster-v1-byocni.yaml   # Backend cluster with Cilium BYOCNI
│   ├── alb-with-sg.yaml                     # ALB with security group
│   └── alb-ingress-cluster.yaml             # ALB for ingress cluster
├── config/
│   └── cilium/
│       ├── values-common.yaml               # Common Cilium config
│       ├── values-ingress.yaml              # Ingress-specific config
│       └── values-backend.yaml              # Backend-specific config
├── scripts/
│   ├── deploy-all.sh                        # Full deployment
│   ├── delete-all.sh                        # Full cleanup
│   ├── install-cilium.sh                    # Install Cilium on cluster
│   └── install-karpenter.sh                 # Install Karpenter on cluster
└── docs/
    ├── ARCHITECTURE.md                      # This file
    └── PROJECT_PLAN.md                      # Implementation plan
```

## Deployment Workflows

### Initial Deployment

```bash
./scripts/deploy-all.sh
```

Creates:
- ingress-cluster-v1
- backend-cluster-v1
- ALB with single target group
- Cilium with ClusterMesh
- Karpenter in both clusters
- Sample applications

### Ingress Cluster Upgrade

```bash
# Add new cluster
./scripts/add-ingress-cluster.sh v2

# Start canary (10% to v2)
./scripts/adjust-alb-canary.sh 10

# Increase gradually
./scripts/adjust-alb-canary.sh 20
./scripts/adjust-alb-canary.sh 50
./scripts/adjust-alb-canary.sh 100

# Remove old cluster
./scripts/remove-ingress-cluster.sh v1
```

### Backend Application Update

```bash
# Deploy v2
./scripts/deploy-app-version.sh backend-app v2

# Start canary (10% to v2)
./scripts/adjust-cilium-canary.sh backend-app 10

# Increase gradually
./scripts/adjust-cilium-canary.sh backend-app 20
./scripts/adjust-cilium-canary.sh backend-app 50
./scripts/adjust-cilium-canary.sh backend-app 100

# Remove v1
kubectl delete deployment backend-app-v1
kubectl delete service backend-app-v1
```

## Monitoring

### Key Metrics

**ALB Level**:
- Request count per target group
- Active connection count per target group
- Target health status
- HTTP 4xx/5xx rates

**Cluster Level**:
- Node count and utilization
- Pod count and status
- Karpenter provisioning metrics
- Cilium connectivity status

**Application Level**:
- Request latency
- Error rates by version
- Session distribution
- Traffic split accuracy

### CloudWatch Dashboards

Create dashboards for:
1. ALB canary progress
2. Cilium service mesh health
3. Karpenter node provisioning
4. Application performance by version

## Cost Optimization

### Spot Instance Strategy

**Configuration**: Mix of Spot and Ondemand via Karpenter
- Diversified instance families
- Automatic fallback to on-demand
- Spot interruption handling via Karpenter

**Expected Savings**: 60-70% on compute costs

### Right-Sizing

**Karpenter Benefits**:
- Provisions exact capacity needed
- Consolidates underutilized nodes
- Terminates empty nodes quickly
- Supports bin-packing for efficiency

### Resource Cleanup

**Automatic**:
- Karpenter removes unused nodes
- Cilium cleans up stale endpoints
- CloudFormation manages all resources

**Manual**:
- Delete old clusters after canary complete
- Remove unused application versions
- Clean up old CloudWatch logs

## Security Considerations

### Network Security

- All clusters in same VPC (no cross-VPC routing)
- Security groups restrict access
- NodePort only accessible from ALB
- Internal NLBs for ClusterMesh

### IAM Security

- Least privilege IAM roles
- Pod Identity for pod-level permissions
- Karpenter uses dedicated role
- No instance profiles except Karpenter nodes

### Application Security

- Cilium network policies (optional)
- Service mesh encryption (optional)
- Secret management via AWS Secrets Manager
- Container image scanning

## Disaster Recovery

### Backup Strategy

**What to Backup**:
- CloudFormation templates (git)
- Kubernetes manifests (git)
- Cilium configurations (git)
- ALB configuration (CloudFormation)

**Not Needed**:
- Cluster state (can be recreated)
- Node configurations (Karpenter recreates)
- Ephemeral data

### Recovery Procedures

**Cluster Failure**:
1. Deploy new cluster with same name
2. Restore Cilium configuration
3. Redeploy applications
4. ClusterMesh reconnects automatically

**ALB Failure**:
1. Delete and recreate ALB stack
2. Target groups reconnect automatically
3. DNS TTL determines downtime

**Total Outage**:
1. Run deploy-all.sh
2. Restore from git
3. Validate ClusterMesh connectivity
4. Resume normal operations

## Future Enhancements

1. **GitOps**: Argo Rollouts for application deployment
2. **Service Mesh Observability**: Hubble UI + Grafana
3. **Advanced Traffic Management**: Header-based routing, A/B testing
4. **Automated Canary**: Flagger for progressive delivery
