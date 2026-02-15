output "node_group_name" {
  description = "The name of the EKS managed node group"
  value       = aws_eks_node_group.this.node_group_name
}

output "node_role_arn" {
  description = "IAM Role ARN used by the EKS worker nodes"
  value       = aws_iam_role.this.arn
}
