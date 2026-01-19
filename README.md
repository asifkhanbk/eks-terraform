# EKS Terraform Configuration

Modular Terraform configuration for deploying production-ready Amazon EKS clusters with comprehensive networking, monitoring, and add-ons.

## Table of Contents

- [Features](#features)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Directory Structure](#directory-structure)
- [Configuration](#configuration)
  - [General Settings](#general-settings)
  - [VPC Configuration](#vpc-configuration)
  - [EKS Cluster Configuration](#eks-cluster-configuration)
  - [Node Groups Configuration](#node-groups-configuration)
  - [Add-ons Configuration](#add-ons-configuration)
  - [Monitoring Configuration](#monitoring-configuration)
- [Outputs](#outputs)
- [Destroying the Cluster](#destroying-the-cluster)
- [Troubleshooting](#troubleshooting)
- [Security Considerations](#security-considerations)

## Features

- **VPC Module** - Production-ready VPC with public/private subnets across multiple AZs, Regional NAT Gateway (single or HA)
- **EKS Module** - EKS cluster with OIDC provider for IAM Roles for Service Accounts (IRSA)
- **Node Groups Module** - Managed node groups with configurable scaling, instance types, and taints/labels
- **Add-ons Module**:
  - CoreDNS, kube-proxy, VPC CNI (AWS managed add-ons)
  - Amazon EBS CSI Driver with gp3 StorageClass
  - AWS Load Balancer Controller for ALB/NLB ingress
  - kube-prometheus-stack (Prometheus, Grafana, Alertmanager) for monitoring

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                                    VPC                                       │
│  ┌────────────────────────────────────────────────────────────────────────┐ │
│  │                         Public Subnets                                  │ │
│  │   ┌──────────────┐   ┌──────────────┐   ┌──────────────┐              │ │
│  │   │    AZ-1a     │   │    AZ-1b     │   │    AZ-1c     │              │ │
│  │   │  NAT Gateway │   │              │   │              │              │ │
│  │   │     ALB      │   │     ALB      │   │     ALB      │              │ │
│  │   └──────────────┘   └──────────────┘   └──────────────┘              │ │
│  └────────────────────────────────────────────────────────────────────────┘ │
│  ┌────────────────────────────────────────────────────────────────────────┐ │
│  │                        Private Subnets                                  │ │
│  │   ┌──────────────┐   ┌──────────────┐   ┌──────────────┐              │ │
│  │   │    AZ-1a     │   │    AZ-1b     │   │    AZ-1c     │              │ │
│  │   │  EKS Nodes   │   │  EKS Nodes   │   │  EKS Nodes   │              │ │
│  │   │              │   │              │   │              │              │ │
│  │   └──────────────┘   └──────────────┘   └──────────────┘              │ │
│  └────────────────────────────────────────────────────────────────────────┘ │
│                                                                              │
│  ┌─────────────────────────────────────────────────────────────────────┐    │
│  │                        EKS Control Plane                             │    │
│  │   • Kubernetes API Server (Public + Private endpoints)               │    │
│  │   • OIDC Provider for IRSA                                          │    │
│  │   • CloudWatch Logging (api, audit, authenticator)                  │    │
│  └─────────────────────────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Prerequisites

| Requirement | Version | Description |
|-------------|---------|-------------|
| Terraform | >= 1.0 | Infrastructure as Code tool |
| AWS CLI | v2.x | AWS command line interface, configured with credentials |
| kubectl | >= 1.29 | Kubernetes command line tool |
| Helm | >= 3.x | Kubernetes package manager (for local testing) |

### AWS Permissions

The IAM user/role executing Terraform needs permissions to manage:
- VPC, Subnets, Route Tables, NAT Gateways, Internet Gateways
- EKS Clusters, Node Groups, OIDC Providers
- IAM Roles and Policies
- EC2 instances, Security Groups
- ELB/ALB/NLB (if using Load Balancer Controller)
- CloudWatch Logs
- S3 and DynamoDB (for state backend)

## Quick Start

### 1. Configure Backend (Optional)

The configuration uses an S3 backend for state management. Update `versions.tf` with your bucket details:

```hcl
backend "s3" {
  bucket         = "your-terraform-state-bucket"
  key            = "eks/terraform.tfstate"
  region         = "us-east-1"
  dynamodb_table = "your-state-lock-table"
  encrypt        = true
}
```

Or remove the backend block to use local state.

### 2. Create Your Configuration

```bash
# Copy the example configuration
cp terraform.tfvars.example tfvars/dev.tfvars

# Edit with your settings
vim tfvars/dev.tfvars
```

### 3. Deploy

```bash
# Initialize Terraform
terraform init

# Review the plan
terraform plan -var-file=tfvars/dev.tfvars

# Apply the configuration
terraform apply -var-file=tfvars/dev.tfvars
```

### 4. Configure kubectl

```bash
# Update kubeconfig (command is also provided in Terraform output)
aws eks update-kubeconfig --region us-east-1 --name <cluster-name>

# Verify connection
kubectl get nodes
```

## Directory Structure

```
terraform/
├── main.tf                    # Root module - orchestrates all child modules
├── variables.tf               # Root input variables with defaults
├── outputs.tf                 # Root outputs (cluster info, kubectl command)
├── providers.tf               # Provider configurations (AWS, Kubernetes, Helm)
├── versions.tf                # Version constraints + S3 backend configuration
├── terraform.tfvars.example   # Example configuration with all options
├── .gitignore                 # Git ignore patterns for tfvars, state files
├── tfvars/
│   └── dev.tfvars             # Development environment configuration
├── modules/
│   ├── vpc/                   # VPC networking module
│   │   ├── main.tf            # VPC, subnets, NAT, route tables
│   │   ├── variables.tf       # VPC input variables
│   │   └── outputs.tf         # VPC outputs (IDs, CIDRs)
│   ├── eks/                   # EKS cluster module
│   │   ├── main.tf            # EKS cluster, IAM roles, OIDC
│   │   ├── variables.tf       # EKS input variables
│   │   └── outputs.tf         # Cluster endpoints, ARNs
│   ├── node-groups/           # Managed node groups module
│   │   ├── main.tf            # Node groups, IAM roles
│   │   ├── variables.tf       # Node group configurations
│   │   └── outputs.tf         # Node group details
│   └── addons/                # EKS add-ons module
│       ├── main.tf            # CoreDNS, VPC CNI, EBS CSI, ALB Controller, Prometheus
│       ├── variables.tf       # Add-on configurations
│       └── outputs.tf         # Add-on status
└── scripts/
    └── pre-destroy.sh         # Cleanup script for safe cluster destruction
```

## Configuration

All configuration options are documented below. See `terraform.tfvars.example` for a complete example.

### General Settings

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `region` | string | `us-east-1` | AWS region for the EKS cluster |
| `cluster_name` | string | **required** | Name of the EKS cluster |
| `cluster_version` | string | `1.29` | Kubernetes version |
| `tags` | map(string) | `{}` | Tags applied to all resources |

### VPC Configuration

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `vpc_cidr` | string | `10.0.0.0/16` | CIDR block for the VPC |
| `availability_zones` | list(string) | `["us-east-1a", "us-east-1b", "us-east-1c"]` | AZs to deploy subnets |
| `private_subnet_cidrs` | list(string) | `["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]` | Private subnet CIDRs |
| `public_subnet_cidrs` | list(string) | `["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]` | Public subnet CIDRs |
| `single_nat_gateway` | bool | `true` | Use single NAT (cost-effective) or one per AZ (HA) |

### EKS Cluster Configuration

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `cluster_endpoint_public_access` | bool | `true` | Enable public API endpoint |
| `cluster_endpoint_private_access` | bool | `true` | Enable private API endpoint |
| `cluster_endpoint_public_access_cidrs` | list(string) | `["0.0.0.0/0"]` | CIDRs allowed to access public endpoint |
| `enable_cluster_logging` | list(string) | `["api", "audit", "authenticator", "controllerManager", "scheduler"]` | CloudWatch log types |

### Node Groups Configuration

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `node_ami_type` | string | `AL2_x86_64` | AMI type (`AL2_x86_64`, `AL2_ARM_64`, `BOTTLEROCKET_x86_64`, etc.) |
| `node_groups` | map(object) | See below | Node group configurations |

#### Node Group Object Schema

```hcl
node_groups = {
  <group_name> = {
    instance_types = list(string)   # e.g., ["t3.medium", "t3.large"]
    capacity_type  = string         # "ON_DEMAND" or "SPOT"
    disk_size      = number         # Root volume size in GB
    desired_size   = number         # Desired number of nodes
    min_size       = number         # Minimum nodes for autoscaling
    max_size       = number         # Maximum nodes for autoscaling
    labels         = map(string)    # Kubernetes labels
    taints         = list(object({  # Kubernetes taints
      key    = string
      value  = string
      effect = string              # "NO_SCHEDULE", "NO_EXECUTE", "PREFER_NO_SCHEDULE"
    }))
  }
}
```

#### Example: Multiple Node Groups

```hcl
node_groups = {
  general = {
    instance_types = ["t3.medium"]
    capacity_type  = "ON_DEMAND"
    disk_size      = 50
    desired_size   = 2
    min_size       = 1
    max_size       = 10
    labels         = { role = "general" }
    taints         = []
  }
  spot = {
    instance_types = ["t3.medium", "t3.large", "t3.xlarge"]
    capacity_type  = "SPOT"
    disk_size      = 50
    desired_size   = 2
    min_size       = 0
    max_size       = 20
    labels         = { role = "spot-workers" }
    taints         = [{
      key    = "spot"
      value  = "true"
      effect = "NO_SCHEDULE"
    }]
  }
}
```

### Add-ons Configuration

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `enable_aws_load_balancer_controller` | bool | `true` | Enable AWS Load Balancer Controller |
| `aws_load_balancer_controller_version` | string | `1.7.1` | Load Balancer Controller Helm version |
| `coredns_version` | string | `null` | CoreDNS version (null = latest compatible) |
| `kube_proxy_version` | string | `null` | kube-proxy version (null = latest compatible) |
| `vpc_cni_version` | string | `null` | VPC CNI version (null = latest compatible) |
| `enable_ebs_csi_driver` | bool | `true` | Enable EBS CSI Driver for persistent volumes |
| `ebs_csi_driver_version` | string | `null` | EBS CSI Driver version (null = latest) |

### Monitoring Configuration

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `enable_kube_prometheus_stack` | bool | `false` | Enable Prometheus, Grafana, Alertmanager |
| `kube_prometheus_stack_version` | string | `58.0.0` | Helm chart version |
| `grafana_ingress_enabled` | bool | `true` | Create ALB Ingress for Grafana |
| `grafana_ingress_host` | string | `""` | Hostname for Grafana (e.g., `grafana.example.com`) |
| `grafana_acm_certificate_arn` | string | `""` | ACM cert ARN for HTTPS (empty = HTTP) |
| `grafana_admin_password` | string | `admin` | Grafana admin password (sensitive) |
| `prometheus_retention` | string | `15d` | Metrics retention period |
| `prometheus_storage_size` | string | `50Gi` | Prometheus PVC size |
| `alertmanager_enabled` | bool | `true` | Enable Alertmanager |

## Outputs

After applying, Terraform provides these outputs:

| Output | Description |
|--------|-------------|
| `vpc_id` | VPC ID |
| `private_subnet_ids` | List of private subnet IDs |
| `public_subnet_ids` | List of public subnet IDs |
| `nat_gateway_ids` | NAT Gateway ID(s) |
| `cluster_name` | EKS cluster name |
| `cluster_endpoint` | Kubernetes API endpoint URL |
| `cluster_security_group_id` | Cluster security group ID |
| `cluster_iam_role_arn` | EKS cluster IAM role ARN |
| `oidc_provider_arn` | OIDC provider ARN for IRSA |
| `oidc_provider_url` | OIDC provider URL |
| `node_groups` | Node group details |
| `node_iam_role_arn` | Node IAM role ARN |
| `configure_kubectl` | kubectl configuration command |

### Accessing Grafana

When monitoring is enabled:

```bash
# Get the ALB URL
kubectl get ingress -n monitoring

# Or describe for full details
kubectl describe ingress grafana -n monitoring

# Default credentials
Username: admin
Password: <configured in tfvars>
```

## Destroying the Cluster

**IMPORTANT:** The AWS Load Balancer Controller creates AWS resources (ALBs, NLBs, Target Groups, Security Groups) outside of Terraform's management. These must be cleaned up **BEFORE** running `terraform destroy`.

### Recommended Destroy Process

```bash
# Step 1: Run the pre-destroy cleanup script
./scripts/pre-destroy.sh <cluster-name> <region>

# Example:
./scripts/pre-destroy.sh eks-cluster-dev us-east-1

# Step 2: Destroy Terraform-managed resources
terraform destroy -var-file=tfvars/dev.tfvars
```

### What the Pre-Destroy Script Does

1. Connects to the cluster and updates kubeconfig
2. Deletes all Ingress resources (triggers ALB deletion)
3. Deletes all LoadBalancer services (triggers NLB/CLB deletion)
4. Waits for Load Balancers to be fully deleted
5. Cleans up orphaned Target Groups
6. Waits for ENIs to be released
7. Removes orphaned Security Groups created by the Load Balancer Controller

### Manual Cleanup (if needed)

If `terraform destroy` gets stuck, check for and manually remove these resources:

```bash
# Get VPC ID from Terraform state or AWS console
VPC_ID="vpc-xxxxxxxxx"

# Check for Load Balancers
aws elbv2 describe-load-balancers \
  --query "LoadBalancers[?VpcId=='$VPC_ID'].[LoadBalancerArn,LoadBalancerName]" \
  --output table

# Check for Target Groups
aws elbv2 describe-target-groups \
  --query "TargetGroups[?VpcId=='$VPC_ID'].[TargetGroupArn,TargetGroupName]" \
  --output table

# Check for Security Groups (excluding default)
aws ec2 describe-security-groups \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query "SecurityGroups[?GroupName!='default'].[GroupId,GroupName]" \
  --output table

# Check for Network Interfaces
aws ec2 describe-network-interfaces \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query "NetworkInterfaces[*].[NetworkInterfaceId,Description]" \
  --output table
```

## Troubleshooting

### Common Issues

#### PVCs stuck in Pending
```bash
# Check if EBS CSI Driver is installed
kubectl get pods -n kube-system -l app.kubernetes.io/name=aws-ebs-csi-driver

# Check StorageClass exists
kubectl get storageclass

# Verify EBS CSI Driver IAM role
kubectl describe sa ebs-csi-controller-sa -n kube-system
```
**Solution:** Ensure `enable_ebs_csi_driver = true` in your tfvars.

#### ALB not created for Ingress
```bash
# Check Load Balancer Controller logs
kubectl logs -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller

# Verify Ingress annotations
kubectl describe ingress <ingress-name> -n <namespace>
```
**Solution:** Ensure Ingress has the annotation `kubernetes.io/ingress.class: alb` or `ingressClassName: alb`.

#### ALB health checks failing
- Verify target pods have correct readiness probes
- Check security group rules allow traffic from ALB
- Verify the health check path returns HTTP 200

#### Nodes not joining cluster
```bash
# Check node group status
aws eks describe-nodegroup --cluster-name <cluster> --nodegroup-name <nodegroup>

# Check EC2 instance console output
aws ec2 get-console-output --instance-id <instance-id>
```

#### Destroy stuck on VPC/Subnets
1. Run the pre-destroy script first
2. Manually delete orphaned Load Balancers and Security Groups
3. Check for and delete orphaned ENIs
4. Retry `terraform destroy`

#### OIDC/IRSA not working
```bash
# Verify OIDC provider exists
aws iam list-open-id-connect-providers

# Check service account annotations
kubectl describe sa <service-account> -n <namespace>
```

## Security Considerations

### Sensitive Data

- **Never commit tfvars files** - They may contain sensitive information like passwords
- **Use AWS Secrets Manager or SSM** - For production secrets instead of tfvars
- **Restrict public API access** - Set `cluster_endpoint_public_access_cidrs` to your IP ranges
- **Enable audit logging** - Include `audit` in `enable_cluster_logging`

### Network Security

- Nodes are deployed in **private subnets** (no direct internet access)
- Internet access via **NAT Gateway** for outbound traffic only
- ALBs are deployed in **public subnets** for ingress traffic
- Security groups are configured with **least privilege** rules

### IAM Best Practices

- Uses **IRSA** (IAM Roles for Service Accounts) instead of node-level permissions
- Separate IAM roles for:
  - EKS cluster control plane
  - Node groups
  - EBS CSI Driver
  - Load Balancer Controller
- All roles follow **least privilege principle**

### State Security

- Terraform state stored in **S3 with encryption**
- State locking via **DynamoDB** to prevent concurrent modifications
- Enable **S3 versioning** for state recovery

## Provider Versions

| Provider | Version |
|----------|---------|
| Terraform | >= 1.0 |
| AWS | >= 5.0 |
| Kubernetes | >= 2.20 |
| Helm | >= 2.9 |
| TLS | >= 4.0 |

## License

This project is provided as-is for educational and production use.
