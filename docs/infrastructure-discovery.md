# AWS Infrastructure Discovery

**Date**: 2025-10-16
**Region**: us-east-1
**AWS Profile**: adfs

## VPC Information

- **VPC ID**: `vpc-0d27233cedf295a99`
- **CIDR Block**: `172.31.0.0/16`
- **State**: available
- **Type**: Default VPC
- **Internet Gateway**: `igw-0d7e70c8f6016e461`

## Subnets

All subnets are public (MapPublicIpOnLaunch: true) and span across 6 availability zones:

| Subnet ID | Availability Zone | CIDR Block | Type |
|-----------|-------------------|------------|------|
| subnet-0e2e72dae69555f47 | us-east-1a | 172.31.80.0/20 | Public |
| subnet-09660d11eb5a53557 | us-east-1b | 172.31.16.0/20 | Public |
| subnet-06aaae9e0411c92cf | us-east-1c | 172.31.32.0/20 | Public |
| subnet-091dfbd29c193853f | us-east-1d | 172.31.0.0/20 | Public |
| subnet-0bc912b296013322d | us-east-1e | 172.31.48.0/20 | Public |
| subnet-05fe7d929dda3414f | us-east-1f | 172.31.64.0/20 | Public |

## Subnet Selection for EKS

For EKS clusters, we'll use at least 2 subnets across different AZs for high availability. Use subnets with TAG: Key=WORKERS Value=yes

**Total Available**: 6 subnets across 6 AZs (excellent for HA)

## Network Connectivity

- Internet Gateway attached: `igw-0d7e70c8f6016e461`
- All subnets have internet connectivity (public subnets)
- No NAT Gateway needed (all subnets are public)

## Notes

- Default VPC provides simplified networking setup
- All subnets support public IP assignment (required for ALB)
- Multi-AZ deployment possible across 6 zones
- VPC CIDR (172.31.0.0/16)
