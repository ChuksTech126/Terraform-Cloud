packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = ">= 1.8.4"
    }
  }
}

source "amazon-ebs" "nginx" {
  ami_name      = "nginx-ami-{{timestamp}}"
  region        = "eu-north-1"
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
    volume_type           = "gp3"
    volume_size           = 8
    delete_on_termination = true
  }

  tags = {
    Name = "nginx-ami"
  }
}

build {
  sources = [
    "source.amazon-ebs.nginx"
  ]

  provisioner "shell" {
    inline = [
      "set -e",
      "sudo dnf upgrade -y",
      "sudo dnf install -y nginx",
      "sudo systemctl enable nginx"
    ]
  }
}
