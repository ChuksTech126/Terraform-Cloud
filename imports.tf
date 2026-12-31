# Import blocks for resources that exist in AWS but are not yet in Terraform state.
# These were created by a previous workspace run. Terraform will adopt them on the
# next apply instead of trying to create them and colliding.

import {
  to = module.ext_lb.aws_route53_record.tooling[0]
  id = "Z03871031JR98OHUJ9AA1_tooling.chuksapp.online_A"
}

import {
  to = module.ext_lb.aws_route53_record.wordpress[0]
  id = "Z03871031JR98OHUJ9AA1_wordpress.chuksapp.online_A"
}

import {
  to = aws_secretsmanager_secret.wordpress_db
  id = "arn:aws:secretsmanager:eu-north-1:050129645498:secret:default/wordpress/database-GmgNhV"
}

import {
  to = aws_secretsmanager_secret.tooling_db
  id = "arn:aws:secretsmanager:eu-north-1:050129645498:secret:default/tooling/database-OVSdPa"
}

import {
  to = module.rds.aws_kms_alias.chuks_alias
  id = "alias/terraform_key"
}
