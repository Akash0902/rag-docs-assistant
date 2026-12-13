data "aws_subnet" "nodes" {
  for_each = toset(var.subnet_ids)
  id       = each.value
}

resource "aws_eks_cluster" "docs" {
  name     = "rag-docs"
  role_arn = var.cluster_role
  version  = var.cluster_version

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = var.subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = true
  }

  lifecycle {
    precondition {
      condition = (
        length(toset([for s in data.aws_subnet.nodes : s.availability_zone])) == 2 &&
        alltrue([for s in data.aws_subnet.nodes : s.vpc_id == var.vpc_id && s.map_public_ip_on_launch])
      )
      error_message = "Choose two public subnets with automatic public IPs in distinct zones of the same VPC."
    }
    precondition {
      condition     = var.admin_role != "" && var.deploy_role != "" && var.admin_role != var.deploy_role
      error_message = "Provide separate administrator and deployment IAM role ARNs."
    }
  }
}

resource "aws_eks_node_group" "workers" {
  cluster_name    = aws_eks_cluster.docs.name
  node_group_name = "rag-workers"
  node_role_arn   = var.node_role
  subnet_ids      = var.subnet_ids
  instance_types  = ["t3.large"]
  ami_type        = "AL2023_x86_64_STANDARD"

  scaling_config {
    desired_size = 2
    min_size     = 2
    max_size     = 3
  }
}

resource "aws_eks_access_entry" "principal" {
  for_each      = { admin = var.admin_role, deploy = var.deploy_role }
  cluster_name  = aws_eks_cluster.docs.name
  principal_arn = each.value
}

resource "aws_eks_access_policy_association" "admin" {
  cluster_name  = aws_eks_cluster.docs.name
  principal_arn = aws_eks_access_entry.principal["admin"].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }
}

resource "aws_eks_access_policy_association" "deploy" {
  cluster_name  = aws_eks_cluster.docs.name
  principal_arn = aws_eks_access_entry.principal["deploy"].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
  access_scope {
    type       = "namespace"
    namespaces = ["rag-docs"]
  }
}

resource "aws_eks_addon" "identity" {
  cluster_name = aws_eks_cluster.docs.name
  addon_name   = "eks-pod-identity-agent"
  depends_on   = [aws_eks_node_group.workers]
}

resource "aws_eks_addon" "storage" {
  cluster_name = aws_eks_cluster.docs.name
  addon_name   = "aws-ebs-csi-driver"
  depends_on   = [aws_eks_addon.identity]

  pod_identity_association {
    service_account = "ebs-csi-controller-sa"
    role_arn        = var.ebs_role
  }
}
