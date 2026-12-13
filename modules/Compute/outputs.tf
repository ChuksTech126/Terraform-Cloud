output "aws_bastion" {
  value = one(aws_instance.bastion_server[*].id)
}

output "public_ip" {
  value = one(aws_instance.bastion_server[*].public_ip)
}