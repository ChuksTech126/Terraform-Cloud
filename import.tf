import {
  to = module.rds.aws_kms_alias.chuks_alias
  id = "alias/terraform_key"
}

# Restore these secrets from scheduled deletion before applying the imports.
import {
  to = aws_secretsmanager_secret.wordpress_db
  id = "prod/wordpress/database"
}

import {
  to = aws_secretsmanager_secret.tooling_db
  id = "prod/tooling/database"
}

import {
  to = module.ext_lb.aws_route53_record.tooling[0]
  id = "${data.aws_route53_zone.main.zone_id}_tooling.chuksapp.online_A"
}

import {
  to = module.ext_lb.aws_route53_record.wordpress[0]
  id = "${data.aws_route53_zone.main.zone_id}_wordpress.chuksapp.online_A"
}
