data "aws_subnet" "public" {
  id = var.subnet_id
}

locals {
  tags = {
    Project   = "rag-docs"
    ManagedBy = "Terraform"
  }
}

resource "aws_security_group" "host" {
  name_prefix = "rag-docs-"
  description = "SSH from the developer address"
  vpc_id      = data.aws_subnet.public.vpc_id

  ingress {
    protocol    = "tcp"
    from_port   = 22
    to_port     = 22
    cidr_blocks = [var.ssh_cidr]
  }

  egress {
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.tags

  lifecycle {
    create_before_destroy = true
  }
}
