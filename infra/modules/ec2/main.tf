data "aws_key_pair" "developer" {
  key_name = var.key_name
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

locals {
  tags = {
    Project   = "rag-docs"
    ManagedBy = "Terraform"
  }
}

resource "aws_instance" "host" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  associate_public_ip_address = true
  key_name                    = data.aws_key_pair.developer.key_name
  vpc_security_group_ids      = [var.security_group_id]
  user_data                   = file("${path.root}/install-docker.sh")
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30
    encrypted             = true
    delete_on_termination = true
  }

  tags = merge(local.tags, { Name = "rag-docs-docker" })

  lifecycle {
    # A newer Ubuntu publication alone should not rebuild the development host.
    ignore_changes = [ami]
  }
}
