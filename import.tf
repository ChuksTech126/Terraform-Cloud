import {
  to = module.rds.aws_kms_alias.chuks_alias
  id = "alias/terraform_key"
}

import {
  to = module.rds.aws_db_instance.chuks_db
  id = "chuks-db-identifier"
}

# Restore these secrets from scheduled deletion before applying the imports.
import {
  to = aws_secretsmanager_secret.wordpress_db
  id = data.aws_secretsmanager_secret.wordpress_db_existing.arn
}

import {
  to = aws_secretsmanager_secret.tooling_db
  id = data.aws_secretsmanager_secret.tooling_db_existing.arn
}

import {
  to = module.ext_lb.aws_route53_record.tooling[0]
  id = "${data.aws_route53_zone.main.zone_id}_tooling.chuksapp.online_A"
}

import {
  to = module.ext_lb.aws_route53_record.wordpress[0]
  id = "${data.aws_route53_zone.main.zone_id}_wordpress.chuksapp.online_A"
}

data "aws_secretsmanager_secret" "wordpress_db_existing" {
  name = "default/wordpress/database"
}

data "aws_secretsmanager_secret" "tooling_db_existing" {
  name = "default/tooling/database"
}
