variable "cluster_role" {
  type = string
}

variable "node_role" {
  type = string
}

variable "ebs_role" {
  type = string
}

variable "deploy_role" {
  type = string
}

variable "admin_role" {
  type = string
}

variable "cluster_version" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "vpc_id" {
  type = string
}
