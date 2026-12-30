removed {
  from = aws_s3_bucket.chuks_new_bucket

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_versioning.chuks_bucket_versioning

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_server_side_encryption_configuration.chuks_bucket_encrypt

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_public_access_block.public_blocked

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_policy.require_tls

  lifecycle {
    destroy = false
  }
}

moved {
  from = module.ext_lb.aws_route53_record.tooling
  to   = module.ext_lb.aws_route53_record.tooling[0]
}

moved {
  from = module.ext_lb.aws_route53_record.wordpress
  to   = module.ext_lb.aws_route53_record.wordpress[0]
}

locals {
  external_ingress_ports = [80, 443]
  environment            = var.environment != null ? var.environment : terraform.workspace
  environment_slug       = replace(lower(local.environment), "_", "-")
  hostname_prefix        = local.environment_slug == "default" ? "" : "${local.environment_slug}-"
  application_hostnames = var.application_hostnames != null ? var.application_hostnames : {
    wordpress = "${local.hostname_prefix}wordpress.${var.domain_name}"
    tooling   = "${local.hostname_prefix}tooling.${var.domain_name}"
  }
  rds_kms_alias = var.rds_kms_alias != null ? var.rds_kms_alias : (
    local.environment_slug == "default" ? "alias/terraform_key" : "alias/${local.environment_slug}-terraform_key"
  )
}

resource "random_password" "wordpress_db" {
  length           = 40
  special          = true
  override_special = "_-"
}

resource "random_password" "tooling_db" {
  length           = 40
  special          = true
  override_special = "_-"
}

resource "aws_secretsmanager_secret" "wordpress_db" {
  name = "${local.environment}/wordpress/database"
}

resource "aws_secretsmanager_secret_version" "wordpress_db" {
  secret_id = aws_secretsmanager_secret.wordpress_db.id
  secret_string = jsonencode({
    username = "wordpress_app"
    password = random_password.wordpress_db.result
    database = "wordpress"
  })
}

resource "aws_secretsmanager_secret" "tooling_db" {
  name = "${local.environment}/tooling/database"
}

resource "aws_secretsmanager_secret_version" "tooling_db" {
  secret_id = aws_secretsmanager_secret.tooling_db.id
  secret_string = jsonencode({
    username = "tooling_app"
    password = random_password.tooling_db.result
    database = "tooling"
  })
}

resource "aws_iam_role" "wordpress_instance" {
  name = "${local.environment}-wordpress-instance"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "wordpress_db_secret" {
  name = "read-wordpress-db-secret"
  role = aws_iam_role.wordpress_instance.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = aws_secretsmanager_secret.wordpress_db.arn
    }]
  })
}

resource "aws_iam_instance_profile" "wordpress_instance" {
  name = "${local.environment}-wordpress-instance"
  role = aws_iam_role.wordpress_instance.name
}

resource "aws_iam_role" "tooling_instance" {
  name = "${local.environment}-tooling-instance"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "tooling_db_secret" {
  name = "read-tooling-db-secret"
  role = aws_iam_role.tooling_instance.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = aws_secretsmanager_secret.tooling_db.arn
    }]
  })
}

resource "aws_iam_role" "bastion_instance" {
  count = var.enable_bastion ? 1 : 0
  name  = "${local.environment}-bastion-instance"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "bastion_database_secrets" {
  count = var.enable_bastion ? 1 : 0
  name  = "read-bastion-database-secrets"
  role  = aws_iam_role.bastion_instance[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["secretsmanager:GetSecretValue"]
      Resource = [
        module.rds.master_user_secret_arn,
        aws_secretsmanager_secret.wordpress_db.arn,
        aws_secretsmanager_secret.tooling_db.arn
      ]
    }]
  })
}

resource "aws_iam_instance_profile" "bastion_instance" {
  count = var.enable_bastion ? 1 : 0
  name  = "${local.environment}-bastion-instance"
  role  = aws_iam_role.bastion_instance[0].name
}

resource "aws_iam_instance_profile" "tooling_instance" {
  name = "${local.environment}-tooling-instance"
  role = aws_iam_role.tooling_instance.name
}

module "Networking" {
  source                  = "./modules/Networking"
  vpc_cidr                = var.vpc_cidr
  availability_zone_count = var.availability_zone_count
  environment             = local.environment
}


module "Security_group" {
  source = "./modules/Security_group"

  ext_ingress         = var.ext_ingress
  nginx_ingress       = var.nginx_ingress
  data                = var.data
  efs                 = var.efs
  vpc_id              = module.Networking.vpc_id
  bastion_admin_cidrs = var.bastion_admin_cidrs
  enable_bastion      = var.enable_bastion
  name_prefix         = var.security_group_prefix
  environment         = local.environment
}

module "rds" {

  source = "./modules/Rds"

  rds                       = var.rds
  rds_port                  = var.rds_port
  identifier                = var.rds_identifier
  kms_alias                 = local.rds_kms_alias
  final_snapshot_identifier = var.rds_final_snapshot_identifier
  subnet_ids                = module.Networking.subnet_ids
  data_SG_id                = module.Security_group.data_SG_id
  environment               = local.environment

}

module "efs" {

  source             = "./modules/Efs"
  name               = var.efs_name
  security_group     = module.Security_group.efs_id
  subnet_ids         = module.Networking.subnet_ids
  mount_target_count = var.availability_zone_count
  kms_key_arn        = module.rds.key_arn
  kms_key_id         = module.rds.key_id
  access_points      = var.access_points
  environment        = local.environment
}

module "wordpress_int_lb" {
  source               = "./modules/Alb"
  name                 = "wordpress-int-lb"
  alb_type             = var.alb_type
  internal             = true
  security_group       = module.Security_group.int_lb_SG_id
  subnets              = module.Networking.subnet_ids
  vpc_id               = module.Networking.vpc_id
  zone_id              = data.aws_route53_zone.main.zone_id
  health_check_matcher = "200-399"
  manage_dns           = false
  environment          = local.environment
}

module "tooling_int_lb" {
  source            = "./modules/Alb"
  name              = "tooling-int-lb"
  alb_type          = var.alb_type
  internal          = true
  security_group    = module.Security_group.int_lb_SG_id
  subnets           = module.Networking.subnet_ids
  vpc_id            = module.Networking.vpc_id
  zone_id           = data.aws_route53_zone.main.zone_id
  health_check_path = "/login.php"
  manage_dns        = false
  environment       = local.environment
}

module "ext_lb" {
  source             = "./modules/Alb"
  name               = var.external_lb_name
  alb_type           = var.alb_type
  internal           = var.internals
  subnets            = module.Networking.public_subnet_ids
  security_group     = module.Security_group.ext_sg_id
  vpc_id             = module.Networking.vpc_id
  zone_id            = data.aws_route53_zone.main.zone_id
  health_check_path  = "/healthz"
  enable_https       = true
  certificate_arn    = aws_acm_certificate_validation.chuksapp.certificate_arn
  environment        = local.environment
  tooling_hostname   = local.application_hostnames.tooling
  wordpress_hostname = local.application_hostnames.wordpress
}

module "wordpress_asg" {
  source            = "./modules/Asg"
  name              = var.wordpress_asg_name
  ami_id            = data.aws_ami.ami.id
  key_name          = var.enable_bastion ? var.keypair : null
  subnet_ids        = module.Networking.subnet_ids
  security_group_id = module.Security_group.webserver_sg_id
  target_group_arns = [module.wordpress_int_lb.target_group_arns]
  min_size          = var.asg_capacities.wordpress.min_size
  max_size          = var.asg_capacities.wordpress.max_size
  desired_capacity  = var.asg_capacities.wordpress.desired_capacity
  user_data = templatefile("${path.module}/scripts/wordpress.sh", {
    efs_id             = module.efs.efs_id
    access_point       = module.efs.wordpress_access_point_id
    aws_region         = var.aws_region
    db_address         = module.rds.address
    db_port            = module.rds.port
    db_secret_arn      = aws_secretsmanager_secret.wordpress_db.arn
    wordpress_hostname = local.application_hostnames.wordpress
    wordpress_version  = var.wordpress_version
    wordpress_sha256   = var.wordpress_sha256
  })
  instance_profile_name = aws_iam_instance_profile.wordpress_instance.name
  depends_on            = [aws_iam_role_policy.wordpress_db_secret]

  environment = local.environment
}

module "tooling_asg" {
  source            = "./modules/Asg"
  name              = var.tooling_asg_name
  ami_id            = data.aws_ami.ami.id
  key_name          = var.enable_bastion ? var.keypair : null
  subnet_ids        = module.Networking.subnet_ids
  security_group_id = module.Security_group.webserver_sg_id
  target_group_arns = [module.tooling_int_lb.target_group_arns]
  min_size          = var.asg_capacities.tooling.min_size
  max_size          = var.asg_capacities.tooling.max_size
  desired_capacity  = var.asg_capacities.tooling.desired_capacity
  user_data = templatefile("${path.module}/scripts/tooling.sh", {
    efs_id          = module.efs.efs_id
    access_point    = module.efs.tooling_access_point_id
    aws_region      = var.aws_region
    db_address      = module.rds.address
    db_port         = module.rds.port
    db_secret_arn   = aws_secretsmanager_secret.tooling_db.arn
    tooling_git_ref = var.tooling_git_ref
  })
  instance_profile_name = aws_iam_instance_profile.tooling_instance.name
  depends_on            = [aws_iam_role_policy.tooling_db_secret]

  environment = local.environment
}

module "nginx_asg" {
  source            = "./modules/Asg"
  name              = "chuks-nginx"
  ami_id            = data.aws_ami.ami.id
  key_name          = var.enable_bastion ? var.keypair : null
  subnet_ids        = module.Networking.public_subnet_ids
  security_group_id = module.Security_group.nginx_SG_id
  target_group_arns = [module.ext_lb.target_group_arns]
  min_size          = var.asg_capacities.nginx.min_size
  max_size          = var.asg_capacities.nginx.max_size
  desired_capacity  = var.asg_capacities.nginx.desired_capacity
  user_data = templatefile("${path.module}/scripts/nginx.sh", {
    wordpress_upstream = module.wordpress_int_lb.dns_name
    tooling_upstream   = module.tooling_int_lb.dns_name
    wordpress_hostname = local.application_hostnames.wordpress
    tooling_hostname   = local.application_hostnames.tooling
  })

  environment = local.environment
}

module "bastion_instance" {
  source         = "./modules/Compute"
  ami_id         = data.aws_ami.ami.id
  subnet_id      = module.Networking.public_subnet_ids[0]
  security_group = module.Security_group.bastion_SG_id
  keypair        = var.keypair
  instance_type  = var.bastion_instance_type
  enable_bastion = var.enable_bastion
  user_data = templatefile("${path.module}/scripts/bastion.sh", {
    aws_region              = var.aws_region
    master_user_secret_arn  = module.rds.master_user_secret_arn
    wordpress_db_secret_arn = aws_secretsmanager_secret.wordpress_db.arn
    tooling_db_secret_arn   = aws_secretsmanager_secret.tooling_db.arn
    db_address              = module.rds.address
    db_port                 = module.rds.port
  })
  instance_profile_name = var.enable_bastion ? aws_iam_instance_profile.bastion_instance[0].name : null
  environment           = local.environment
}

