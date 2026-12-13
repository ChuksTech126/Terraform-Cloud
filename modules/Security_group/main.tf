resource "aws_security_group" "ext_SG" {
  vpc_id = var.vpc_id
  name   = "${var.environment} - ext-sg-name"
  tags = {
    Name = "${var.environment} - ext-sg-name"
  }

  dynamic "ingress" {
    for_each = var.ext_ingress

    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]

    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
  }
}


resource "aws_security_group" "bastion_SG" {
  vpc_id = var.vpc_id
  name   = "${var.environment} - bastion-sg-name"
  tags = {
    Name = "${var.environment} - bastion-sg-name"
  }

  dynamic "ingress" {
    for_each = var.enable_bastion && length(var.bastion_admin_cidrs) > 0 ? [22] : []

    content {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = var.bastion_admin_cidrs

    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
  }
}


resource "aws_security_group" "nginx_SG" {
  vpc_id = var.vpc_id
  name   = "${var.environment} - nginx-sg-name"
  tags = {
    Name = "${var.environment} - nginx-sg-name"
  }

  dynamic "ingress" {
    for_each = var.nginx_ingress

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.ext_SG.id]

    }
  }

  dynamic "ingress" {
    for_each = var.enable_bastion ? [22] : []

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.bastion_SG.id]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
  }
}


resource "aws_security_group" "int_lb_SG" {
  vpc_id = var.vpc_id
  name   = "${var.environment} - int-lb-sg"
  tags = {
    Name = "${var.environment} - int-lb-sg"
  }

  dynamic "ingress" {
    for_each = var.nginx_ingress

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.nginx_SG.id]

    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
  }
}

resource "aws_security_group" "webserver_SG" {
  vpc_id = var.vpc_id
  name   = "${var.environment} - webserver-sg"
  tags = {
    Name = "${var.environment} - webserver-sg"
  }

  dynamic "ingress" {
    for_each = var.nginx_ingress

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.int_lb_SG.id]

    }
  }

  dynamic "ingress" {
    for_each = var.enable_bastion ? [22] : []

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.bastion_SG.id]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
  }
}

resource "aws_security_group" "data_SG" {
  vpc_id = var.vpc_id
  name   = "${var.environment} - data-sg"
  tags = {
    Name = "${var.environment} - data_sg"
  }

  dynamic "ingress" {
    for_each = var.data

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.webserver_SG.id]

    }
  }

  dynamic "ingress" {
    for_each = var.enable_bastion ? var.data : []

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.bastion_SG.id]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
  }
}


resource "aws_security_group" "efs_SG" {
  vpc_id = var.vpc_id
  name   = "${var.environment} - efs_sg"
  tags = {
    Name = "${var.environment} - efs_sg"
  }

  dynamic "ingress" {
    for_each = var.efs

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.webserver_SG.id]

    }
  }

  dynamic "ingress" {
    for_each = var.enable_bastion ? var.efs : []

    content {
      from_port       = ingress.value
      to_port         = ingress.value
      protocol        = "tcp"
      security_groups = [aws_security_group.bastion_SG.id]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
  }
} 