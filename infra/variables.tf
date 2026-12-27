variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "subnet_id" {
  type        = string
  description = "Existing public subnet with an internet gateway route."
}

variable "key_name" {
  type        = string
  description = "Existing EC2 key pair for VS Code Remote SSH."
}

variable "ssh_cidr" {
  type = string
  validation {
    condition     = can(cidrnetmask(var.ssh_cidr)) && endswith(var.ssh_cidr, "/32")
    error_message = "Use your public IPv4 address with a /32 prefix."
  }
}

variable "enable_eks" {
  type    = bool
  default = false
}

variable "second_subnet_id" {
  type    = string
  default = ""
}

variable "eks_version" {
  type    = string
  default = "1.35"
}

variable "admin_role" {
  type    = string
  default = ""
}

variable "deploy_role" {
  type    = string
  default = ""
}

variable "instance_type" {
  type        = string
  description = "Explicit amd64 instance selection matching the bootstrap stack."
  validation {
    condition     = contains(["t3.small", "c7i-flex.large", "m7i-flex.large"], var.instance_type)
    error_message = "Choose an approved amd64 instance and check current regional eligibility."
  }
}
