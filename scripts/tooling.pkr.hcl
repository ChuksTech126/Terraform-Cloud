packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = ">= 1.8.4"
    }
  }
}

source "amazon-ebs" "tooling" {
  region        = "eu-north-1"
  ami_name      = "chuks-tooling-{{timestamp}}"
  ssh_username  = "ec2-user"
  instance_type = "t3.micro"

  source_ami_filter {
    most_recent = true
    owners      = ["137112412989"]

    filters = {
      name                = "al2023-ami-2023.*-x86_64"
      virtualization-type = "hvm"
      root-device-type    = "ebs"
    }
  }

  launch_block_device_mappings {
    device_name           = "/dev/sda1"
    volume_size           = 20
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = {
    Name = "chuks-tooling"
  }
}

build {
  sources = [
    "source.amazon-ebs.tooling"
  ]

  provisioner "shell" {
    inline = [
      "sudo dnf upgrade -y",
      "sudo dnf install -y amazon-efs-utils git httpd mariadb105 php php-fpm php-json php-mysqli awscli-2 jq tar util-linux curl-minimal openssl"
    ]
  }
}
