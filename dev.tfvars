vpc_cidr                      = "172.16.10.0/24"
environment                   = "dev"
bucket_name                   = "chuks-pbl-dev-20261205"
rds_identifier                = "dev-chuks-db-identifier"
rds_kms_alias                 = "alias/dev-terraform-key-tf"
rds_final_snapshot_identifier = "dev-chuks-db-final-snapshot"
efs_name                      = "chuks-efs-tf"
application_hostnames = {
  wordpress = "dev-wordpress.chuksapp.online"
  tooling   = "dev-tooling.chuksapp.online"
}
asg_capacities = {
  wordpress = { min_size = 1, max_size = 2, desired_capacity = 1 }
  tooling   = { min_size = 1, max_size = 2, desired_capacity = 1 }
  nginx     = { min_size = 1, max_size = 2, desired_capacity = 1 }
}