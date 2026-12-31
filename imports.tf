# Import blocks for resources that exist in AWS but are not yet in Terraform state.
# These were created by a previous workspace run. Terraform will adopt them on the
# next apply instead of trying to create them and colliding.

import {
  to = module.rds.aws_kms_alias.chuks_alias
  id = "alias/terraform_key"
}
