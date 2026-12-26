# dev environment: calls the platform modules with dev-sized values.

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  name = "paved-road-dev"
  azs  = slice(data.aws_availability_zones.available.names, 0, 2)
}

module "network" {
  source = "../../modules/network"

  name               = local.name
  cidr               = "10.0.0.0/16"
  azs                = local.azs
  single_nat_gateway = true # dev: one NAT for both AZs
}

module "eks" {
  source = "../../modules/eks"

  name                = local.name
  kubernetes_version  = "1.37"
  vpc_id              = module.network.vpc_id
  private_subnet_ids  = module.network.private_subnet_ids
  public_access_cidrs = var.admin_cidrs
  system_node_count   = 2
}
