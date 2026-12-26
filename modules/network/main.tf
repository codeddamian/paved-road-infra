# Paved Road network: wraps the community VPC module with the platform's defaults,
# so an environment only chooses a name, a CIDR and how many AZs.

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = var.name
  cidr = var.cidr
  azs  = var.azs

  # One /20 private and one /24 public subnet per AZ, carved out of the VPC CIDR.
  # Private: nodes and pods (EKS VPC CNI gives pods VPC IPs, so private subnets need room).
  # Public: only load balancers and the NAT gateway.
  private_subnets = [for i, _ in var.azs : cidrsubnet(var.cidr, 4, i)]
  public_subnets  = [for i, _ in var.azs : cidrsubnet(var.cidr, 8, 48 + i)]

  # NAT lets private nodes pull images and reach AWS APIs.
  # dev: one shared NAT gateway (~$32/month + traffic) instead of one per AZ (cheaper, but an AZ outage cuts egress).
  enable_nat_gateway     = true
  single_nat_gateway     = var.single_nat_gateway
  one_nat_gateway_per_az = !var.single_nat_gateway

  enable_dns_hostnames = true
  enable_dns_support   = true

  # Tags the AWS Load Balancer Controller uses to find where to put load balancers.
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }

  # VPC flow logs to CloudWatch: who talked to whom (security investigations). Off by default in dev for cost.
  enable_flow_log                                 = var.enable_flow_log
  create_flow_log_cloudwatch_log_group            = var.enable_flow_log
  create_flow_log_cloudwatch_iam_role             = var.enable_flow_log
  flow_log_cloudwatch_log_group_retention_in_days = 30

  tags = var.tags
}
