output "coredns_addon" {
  description = "CoreDNS add-on attributes"
  value = {
    arn     = aws_eks_addon.coredns.arn
    version = aws_eks_addon.coredns.addon_version
  }
}

output "kube_proxy_addon" {
  description = "kube-proxy add-on attributes"
  value = {
    arn     = aws_eks_addon.kube_proxy.arn
    version = aws_eks_addon.kube_proxy.addon_version
  }
}

output "vpc_cni_addon" {
  description = "VPC CNI add-on attributes"
  value = {
    arn     = aws_eks_addon.vpc_cni.arn
    version = aws_eks_addon.vpc_cni.addon_version
  }
}

output "aws_load_balancer_controller_role_arn" {
  description = "IAM role ARN for AWS Load Balancer Controller"
  value       = var.enable_aws_load_balancer_controller ? aws_iam_role.aws_load_balancer_controller[0].arn : null
}

output "ebs_csi_driver_role_arn" {
  description = "IAM role ARN for EBS CSI Driver"
  value       = var.enable_ebs_csi_driver ? aws_iam_role.ebs_csi_driver[0].arn : null
}

# -----------------------------------------------------------------------------
# Monitoring Stack Outputs
# -----------------------------------------------------------------------------

output "monitoring_namespace" {
  description = "Namespace where monitoring stack is deployed"
  value       = var.enable_kube_prometheus_stack ? kubernetes_namespace_v1.monitoring[0].metadata[0].name : null
}

output "grafana_admin_password" {
  description = "Grafana admin password"
  value       = var.enable_kube_prometheus_stack ? var.grafana_admin_password : null
  sensitive   = true
}

output "prometheus_stack_status" {
  description = "Status of the kube-prometheus-stack Helm release"
  value       = var.enable_kube_prometheus_stack ? helm_release.kube_prometheus_stack[0].status : null
}
