variable "subnet_ids" {
  type = list(string)
}

variable "mount_target_count" {
  type = number
}

variable "name" {
  type = string
}


variable "security_group" {
  type = string
}

variable "kms_key_id" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "access_points" {
  type = map(object({
    path        = string
    uid         = number
    gid         = number
    permissions = string
  }))
}

variable "environment" {
  type        = string
  description = "the environment"
}