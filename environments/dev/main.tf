provider "aws" {
  region = var.region
}

module "vpc" {
  source          = "../../modules/vpc"
  name            = var.name
  vpc_cidr        = var.vpc_cidr
  public_subnets  = var.public_subnets
  private_subnets = var.private_subnets
}

module "eks" {
  source                = "../../modules/eks"
  cluster_name          = "${var.name}-cluster"
  cluster_version       = var.cluster_version
  private_access        = true
  public_access         = false
  private_subnet_ids    = module.vpc.private_subnet_ids
  enabled_log_types     = var.enabled_log_types
  secrets_kms_key_arn   = var.secrets_kms_key_arn
  vpc_id                = module.vpc.vpc_id
}

module "eks_nodegroup" {
  source         = "../../modules/eks_nodegroup"
  cluster_name   = module.eks.cluster_name   
  nodegroup_name = "${var.name}-ng"
  instance_type  = var.node_instance_type
  subnet_ids     = module.vpc.private_subnet_ids
  ssh_key_name   = ""

  depends_on = [module.eks]  
}

