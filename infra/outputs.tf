output "instance_id" {
  value = module.ec2.instance_id
}

output "public_ip" {
  value = module.ec2.public_ip
}

output "cluster_name" {
  value = one(module.eks[*].name)
}
