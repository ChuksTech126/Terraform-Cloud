resource "aws_kms_key" "chuks_kms" {
  deletion_window_in_days = 30
  enable_key_rotation     = true
  tags = {
    Name = "${var.environment} - chuks-kms"
  }
}

resource "aws_kms_alias" "chuks_alias" {
  name          = var.kms_alias
  target_key_id = aws_kms_key.chuks_kms.key_id
}



resource "aws_db_subnet_group" "chuks_db_subnet" {
  subnet_ids = var.subnet_ids
  name       = lower("${var.environment}-chuks-db-subnet-group-tf")
}


resource "aws_db_instance" "chuks_db" {
  identifier                  = lower("${var.identifier}-${var.environment}")
  engine                      = var.rds
  engine_version              = "8.4.13"
  allocated_storage           = 20
  storage_type                = "gp3"
  instance_class              = "db.t3.micro"
  publicly_accessible         = false
  port                        = var.rds_port
  username                    = "Chuks"
  manage_master_user_password = true
  storage_encrypted           = true
  kms_key_id                  = aws_kms_key.chuks_kms.arn
  deletion_protection         = false
  tags = {
    Name = "${var.environment} - chuks-db"
  }

  skip_final_snapshot       = false
  final_snapshot_identifier = var.final_snapshot_identifier

  db_subnet_group_name = aws_db_subnet_group.chuks_db_subnet.name

  lifecycle {
    prevent_destroy = false
  }

  vpc_security_group_ids = [
    var.data_SG_id
  ]

}