packer {
  required_plugins {
    amazon = {
      version = ">= 1.8.4"
      source  = "github.com/hashicorp/amazon"
    }
  }
}

source "amazon-ebs" "wordpress" {
  instance_type = "t3.micro"
  ami_name      = "wordpress-ami-{{timestamp}}"
  ssh_username  = "ec2-user"
  region        = "eu-north-1"

  source_ami_filter {
    owners      = ["137112412989"]
    most_recent = true
    filters = {
      virtualization-type = "hvm"
      root-device-type    = "ebs"
      name                = "al2023-ami-2023.*-x86_64"
    }
  }

  launch_block_device_mappings {
    device_name           = "/dev/xvda"
    volume_size           = 15
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = {
    Name = "wordpress-ami"
  }
}

build {
  sources = [
    "source.amazon-ebs.wordpress"
  ]

  provisioner "shell" {
    inline = [
      "sudo dnf upgrade -y",
      "sudo dnf install -y httpd php php-fpm php-mysqli php-json mariadb105 amazon-efs-utils tar awscli-2 jq python3 util-linux curl-minimal openssl"
    ]
  }
}