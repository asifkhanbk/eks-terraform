# -----------------------------------------------------------------------------
# Data Sources
# -----------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

# -----------------------------------------------------------------------------
# VPC Module
# -----------------------------------------------------------------------------

module "vpc" {
  source = "./modules/vpc"

  cluster_name         = var.cluster_name
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  private_subnet_cidrs = var.private_subnet_cidrs
  public_subnet_cidrs  = var.public_subnet_cidrs
  single_nat_gateway   = var.single_nat_gateway

  tags = var.tags
}

# -----------------------------------------------------------------------------
# EKS Cluster Module
# -----------------------------------------------------------------------------

module "eks" {
  source = "./modules/eks"

  cluster_name    = var.cluster_name
  cluster_version = var.cluster_version

  vpc_id          = module.vpc.vpc_id
  vpc_cidr        = var.vpc_cidr
  private_subnets = module.vpc.private_subnet_ids

  cluster_endpoint_public_access       = var.cluster_endpoint_public_access
  cluster_endpoint_private_access      = var.cluster_endpoint_private_access
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
  enable_cluster_logging               = var.enable_cluster_logging

  tags = var.tags
}

# -----------------------------------------------------------------------------
# Node Groups Module
# -----------------------------------------------------------------------------

module "node_groups" {
  source = "./modules/node-groups"

  cluster_name    = module.eks.cluster_name
  cluster_version = var.cluster_version

  subnet_ids    = module.vpc.private_subnet_ids
  node_groups   = var.node_groups
  node_ami_type = var.node_ami_type

  cluster_security_group_id              = module.eks.cluster_security_group_id
  cluster_primary_security_group_id      = module.eks.cluster_primary_security_group_id
  cluster_certificate_authority_data     = module.eks.cluster_certificate_authority_data
  cluster_endpoint                       = module.eks.cluster_endpoint

  tags = var.tags

  depends_on = [module.eks]
}

# -----------------------------------------------------------------------------
# EKS Add-ons Module
# -----------------------------------------------------------------------------

module "addons" {
  source = "./modules/addons"

  cluster_name                         = module.eks.cluster_name
  cluster_version                      = var.cluster_version
  cluster_oidc_provider_arn            = module.eks.oidc_provider_arn
  cluster_oidc_provider_url            = module.eks.oidc_provider_url

  enable_aws_load_balancer_controller  = var.enable_aws_load_balancer_controller
  aws_load_balancer_controller_version = var.aws_load_balancer_controller_version

  coredns_version    = var.coredns_version
  kube_proxy_version = var.kube_proxy_version
  vpc_cni_version    = var.vpc_cni_version

  # EBS CSI Driver (required for persistent volumes)
  enable_ebs_csi_driver  = var.enable_ebs_csi_driver
  ebs_csi_driver_version = var.ebs_csi_driver_version

  # Monitoring Stack (Prometheus + Grafana)
  enable_kube_prometheus_stack  = var.enable_kube_prometheus_stack
  kube_prometheus_stack_version = var.kube_prometheus_stack_version
  grafana_ingress_enabled       = var.grafana_ingress_enabled
  grafana_ingress_host          = var.grafana_ingress_host
  grafana_acm_certificate_arn   = var.grafana_acm_certificate_arn
  grafana_admin_password        = var.grafana_admin_password
  prometheus_retention          = var.prometheus_retention
  prometheus_storage_size       = var.prometheus_storage_size
  alertmanager_enabled          = var.alertmanager_enabled

  vpc_id = module.vpc.vpc_id
  region = var.region

  tags = var.tags

  depends_on = [module.node_groups]
}
