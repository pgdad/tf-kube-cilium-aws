output "karpenter_release_status" {
  description = "Status of Karpenter Helm release"
  value       = helm_release.karpenter.status
}

output "karpenter_namespace" {
  description = "Namespace where Karpenter is installed"
  value       = helm_release.karpenter.namespace
}

output "karpenter_controller_role_arn" {
  description = "ARN of Karpenter controller IAM role"
  value       = aws_iam_role.karpenter_controller.arn
}

output "karpenter_sqs_queue_name" {
  description = "Name of Karpenter SQS queue"
  value       = aws_sqs_queue.karpenter.name
}
