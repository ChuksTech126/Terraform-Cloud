locals {
  efs_name = trim(var.name, "\"")
}

resource "aws_efs_file_system" "chuks_efs" {
  creation_token = join("-", [var.environment, local.efs_name])
  encrypted      = true
  kms_key_id     = var.kms_key_arn

  tags = {
    Name = join("-", [var.environment, local.efs_name])
  }
}

resource "aws_efs_mount_target" "chuks_mount_target" {
  count           = var.mount_target_count
  file_system_id  = aws_efs_file_system.chuks_efs.id
  subnet_id       = var.subnet_ids[count.index]
  security_groups = [var.security_group]
}

resource "aws_efs_access_point" "chuks_efs_access_point" {
  for_each       = var.access_points
  file_system_id = aws_efs_file_system.chuks_efs.id

  posix_user {
    uid = each.value.uid
    gid = each.value.gid
  }

  root_directory {
    path = each.value.path

    creation_info {
      owner_uid   = each.value.uid
      owner_gid   = each.value.gid
      permissions = each.value.permissions
    }
  }

  tags = {
    Name = "${var.environment} - ${local.efs_name}-${each.key}"
  }
}