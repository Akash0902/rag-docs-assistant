module "networking" {
  source    = "./modules/networking"
  subnet_id = var.subnet_id
  ssh_cidr  = var.ssh_cidr
}

module "ec2" {
  instance_type     = var.instance_type
  source            = "./modules/ec2"
  subnet_id         = var.subnet_id
  security_group_id = module.networking.security_group_id
  key_name          = var.key_name
}

# Preserve addresses if upgrading the original single-file configuration.
moved {
  from = aws_instance.host
  to   = module.ec2.aws_instance.host
}

moved {
  from = aws_security_group.host
  to   = module.networking.aws_security_group.host
}

data "aws_caller_identity" "current" {}

locals {
  role_prefix = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/rag-docs-${var.region}"
}

module "eks" {
  count           = var.enable_eks ? 1 : 0
  source          = "./modules/eks"
  subnet_ids      = [var.subnet_id, var.second_subnet_id]
  vpc_id          = module.networking.vpc_id
  cluster_role    = "${local.role_prefix}-cluster"
  node_role       = "${local.role_prefix}-nodes"
  ebs_role        = "${local.role_prefix}-ebs"
  deploy_role     = var.deploy_role
  admin_role      = var.admin_role
  cluster_version = var.eks_version
}
