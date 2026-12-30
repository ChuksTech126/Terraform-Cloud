variable "vpc_cidr" {
  type    = string
  default = null
}

variable "availability_zone_count" {
  description = "Number of availability zones and public/private subnet pairs (2-8)."
  type        = number
  default     = 2
  validation {
    condition     = var.availability_zone_count >= 2 && var.availability_zone_count <= 8 && floor(var.availability_zone_count) == var.availability_zone_count
    error_message = "availability_zone_count must be a whole number between 2 and 8."
  }
}

variable "asg_capacities" {
  description = "Per-tier minimum, maximum, and initial desired Auto Scaling Group capacities."
  type = object({
    wordpress = object({
      min_size         = number
      max_size         = number
      desired_capacity = number
    })
    tooling = object({
      min_size         = number
      max_size         = number
      desired_capacity = number
    })
    nginx = object({
      min_size         = number
      max_size         = number
      desired_capacity = number
    })
  })
  default = {
    wordpress = { min_size = 1, max_size = 3, desired_capacity = 1 }
    tooling   = { min_size = 1, max_size = 2, desired_capacity = 1 }
    nginx     = { min_size = 1, max_size = 2, desired_capacity = 1 }
  }
  validation {
    condition = alltrue([
      for capacity in values(var.asg_capacities) :
      capacity.min_size >= 0 &&
      capacity.min_size <= capacity.desired_capacity &&
      capacity.desired_capacity <= capacity.max_size &&
      floor(capacity.min_size) == capacity.min_size &&
      floor(capacity.desired_capacity) == capacity.desired_capacity &&
      floor(capacity.max_size) == capacity.max_size
    ])
    error_message = "Each ASG capacity must use whole numbers satisfying 0 <= min_size <= desired_capacity <= max_size."
  }
}

variable "aws_region" {
  type    = string
  default = "eu-north-1"
}

variable "bastion_admin_cidrs" {
  type = list(string)
}

variable "enable_bastion" {
  type    = bool
  default = false
  validation {
    condition     = !var.enable_bastion || (var.keypair != null && length(var.bastion_admin_cidrs) > 0)
    error_message = "When enabling the bastion, set keypair and at least one bastion_admin_cidrs entry."
  }
}

variable "security_group_prefix" {
  type    = string
  default = ""
}

variable "nginx_ingress" {
  type = list(number)
}

variable "data" {
  type = list(string)
}

variable "efs" {
  type = list(number)
}

variable "rds" {
  type = string
}

variable "rds_port" {
  type = number
}

variable "rds_identifier" {
  type    = string
  default = "chuks-db-identifier"
}

variable "rds_kms_alias" {
  type    = string
  default = null
}

variable "rds_final_snapshot_identifier" {
  type    = string
  default = "chuks-db-final-snapshot"
}

variable "external_lb_name" {
  type    = string
  default = "ext-lb"
}

variable "internal_lb_name" {
  type    = string
  default = "int-lb"
}

variable "wordpress_asg_name" {
  type    = string
  default = "chuks-wordpress"
}

variable "tooling_asg_name" {
  type    = string
  default = "chuks-tooling"
}

variable "bastion_instance_type" {
  type    = string
  default = "t3.micro"
}

variable "external_acm_certificate_arn" {
  type    = string
  default = null
}

variable "efs_name" {
  type = string
}

variable "access_points" {
  type = map(object({
    path        = string
    uid         = number
    gid         = number
    permissions = string
  }))

  default = {
    wordpress = {
      path        = "/wordpress"
      uid         = 1000
      gid         = 1000
      permissions = "0775"
    }
    tooling = {
      path        = "/tooling"
      uid         = 1001
      gid         = 1001
      permissions = "0775"
    }
  }
}


variable "internals" {
  type = bool
}

variable "internal" {
  type = bool
}

variable "alb_type" {
  type = string
}

variable "keypair" {
  type    = string
  default = null
}

variable "ext_ingress" {
  type = list(number)
}

variable "domain_name" {
  type    = string
  default = "chuksapp.online"
}

variable "application_hostnames" {
  description = "Optional overrides for the environment-specific WordPress and Tooling DNS names."
  type = object({
    wordpress = string
    tooling   = string
  })
  default = null
  validation {
    condition = var.application_hostnames == null ? true : (
      lower(trimspace(var.application_hostnames.wordpress)) != lower(trimspace(var.application_hostnames.tooling)) && alltrue([
        for hostname in [
          var.application_hostnames.wordpress,
          var.application_hostnames.tooling
        ] :
        hostname == trimspace(hostname) &&
        can(regex(
          "^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$",
          hostname
        )) &&
        endswith(lower(trimspace(hostname)), ".${lower(var.domain_name)}")
      ])
    )
    error_message = "WordPress and Tooling hostnames must be distinct names beneath domain_name."
  }
}

variable "wordpress_version" {
  description = "Exact WordPress release installed by the bootstrap script."
  type        = string
  default     = "7.2"
  validation {
    condition     = can(regex("^[0-9]+[.][0-9]+([.][0-9]+)?$", var.wordpress_version))
    error_message = "wordpress_version must be an exact numeric release such as 7.2 or 7.2.1."
  }
}

variable "wordpress_sha256" {
  description = "SHA-256 checksum for the selected WordPress release archive."
  type        = string
  default     = "acacf7a3a824549863e0815ad0f6b2733af8e57483957d44144bf1ba0fa8fc40"
  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.wordpress_sha256))
    error_message = "wordpress_sha256 must be a 64-character lowercase SHA-256 digest."
  }
}

variable "tooling_git_ref" {
  description = "Immutable 40-character commit used to build the Tooling EFS contents."
  type        = string
  default     = "c201c3afc987ffbcdf42b0bc2f214ae2e5d932f6"
  validation {
    condition     = can(regex("^[0-9a-f]{40}$", var.tooling_git_ref))
    error_message = "tooling_git_ref must be a full lowercase 40-character Git commit SHA."
  }
}

variable "environment" {
  type        = string
  description = "the environment"
  default     = null
  validation {
    condition     = var.environment == null ? true : trimspace(var.environment) != ""
    error_message = "environment must not be empty when set."
  }
}