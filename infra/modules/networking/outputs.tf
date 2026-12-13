output "security_group_id" {
  value = aws_security_group.host.id
}

output "vpc_id" {
  value = data.aws_subnet.public.vpc_id
}
