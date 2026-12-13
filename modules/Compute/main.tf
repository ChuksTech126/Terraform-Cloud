resource "aws_instance" "bastion_server" {
  count                       = var.enable_bastion ? 1 : 0
  ami                         = var.ami_id
  instance_type               = var.instance_type
  key_name                    = var.keypair
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [var.security_group]
  associate_public_ip_address = true
  user_data                   = var.user_data == "" ? null : var.user_data

  iam_instance_profile = var.instance_profile_name

  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = "${var.environment} - bastion-server"
  }
}
