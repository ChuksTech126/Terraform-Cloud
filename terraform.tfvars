aws_region              = "eu-north-1"
domain_name             = "chuksapp.online"
environment             = "default"
vpc_cidr                = "172.16.10.0/24"
availability_zone_count = 2
application_hostnames = {
  wordpress = "wordpress.chuksapp.online"
  tooling   = "tooling.chuksapp.online"
}
wordpress_version = "7.2"
wordpress_sha256  = "acacf7a3a824549863e0815ad0f6b2733af8e57483957d44144bf1ba0fa8fc40"
tooling_git_ref   = "c201c3afc987ffbcdf42b0bc2f214ae2e5d932f6"
asg_capacities = {
  wordpress = { min_size = 1, max_size = 3, desired_capacity = 1 }
  tooling   = { min_size = 1, max_size = 2, desired_capacity = 1 }
  nginx     = { min_size = 1, max_size = 2, desired_capacity = 1 }
}

nginx_ingress = [80]
data          = ["3306"]
efs           = [2049]
ext_ingress   = [80, 443]


rds      = "mysql"
rds_port = 3306
efs_name = "chuks-efs"

internal            = true
internals           = false
alb_type            = "application"
keypair             = "pro18"
enable_bastion      = true
bastion_admin_cidrs = ["102.89.82.199/32"]
environment = "preprod"
