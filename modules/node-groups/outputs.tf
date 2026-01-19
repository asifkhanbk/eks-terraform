output "node_groups" {
  description = "Map of node group names to their attributes"
  value = {
    for k, v in aws_eks_node_group.this : k => {
      arn           = v.arn
      id            = v.id
      status        = v.status
      capacity_type = v.capacity_type
      scaling_config = {
        desired_size = v.scaling_config[0].desired_size
        min_size     = v.scaling_config[0].min_size
        max_size     = v.scaling_config[0].max_size
      }
    }
  }
}

output "node_iam_role_arn" {
  description = "IAM role ARN used by the node groups"
  value       = aws_iam_role.node.arn
}

output "node_iam_role_name" {
  description = "IAM role name used by the node groups"
  value       = aws_iam_role.node.name
}

output "node_security_group_id" {
  description = "Security group ID for the node groups"
  value       = aws_security_group.node.id
}
