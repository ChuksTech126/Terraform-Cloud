packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = ">= 1.8.4"
    }
  }
}

source "amazon-ebs" "bastion" {
  region        = "eu-north-1"
  ami_name      = "bastion-ami-{{timestamp}}"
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
    Name = "bastion-packer"
  }
}

build {
  sources = [
    "source.amazon-ebs.bastion"
  ]

  provisioner "shell" {
    inline = [
      "set -e",
      "sudo dnf upgrade -y",
      "sudo dnf install -y git ansible-core mariadb105 awscli-2 jq"
    ]
  }
}
