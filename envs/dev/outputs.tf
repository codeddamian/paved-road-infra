output "cluster_name" {
  description = "Use with: aws eks update-kubeconfig --region eu-north-1 --name <cluster_name>"
  value       = module.eks.cluster_name
}

output "vpc_id" {
  description = "VPC id."
  value       = module.network.vpc_id
}
