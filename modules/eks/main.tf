# Paved Road EKS: wraps the community EKS module with the platform's defaults
# (private nodes, encrypted secrets, audit logs, access entries, Pod Identity).

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.31.0"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  vpc_id     = var.vpc_id
  subnet_ids = var.private_subnet_ids # nodes live in private subnets only

  # API endpoint: private for nodes; public only from the CIDRs you allow (your IP, CI runners).
  endpoint_private_access      = true
  endpoint_public_access       = length(var.public_access_cidrs) > 0
  endpoint_public_access_cidrs = var.public_access_cidrs

  # Who can use kubectl: EKS access entries (AWS API), not the old aws-auth ConfigMap.
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  # Control-plane logs to CloudWatch: api + audit (who did what) + authenticator (who logged in).
  enabled_log_types                      = ["api", "audit", "authenticator"]
  cloudwatch_log_group_retention_in_days = 30

  # Core add-ons managed by EKS (versions follow the Kubernetes version).
  # vpc-cni before nodes: otherwise new nodes have no pod networking.
  addons = {
    vpc-cni = {
      before_compute = true
    }
    kube-proxy             = {}
    coredns                = {}
    eks-pod-identity-agent = {} # pods get AWS roles without static keys (successor to IRSA)
  }

  # A small fixed node group for platform pods (Argo CD, controllers).
  # App capacity comes later from Karpenter, which needs these nodes to run on.
  eks_managed_node_groups = {
    system = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = var.system_instance_types
      capacity_type  = "ON_DEMAND"

      min_size     = var.system_node_count
      max_size     = var.system_node_count + 1
      desired_size = var.system_node_count

      # IMDSv2 only, and pods can't reach the node's metadata (and so its IAM role).
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 1
      }

      labels = {
        "paved-road/node-role" = "system"
      }
    }
  }

  tags = var.tags
}
