variable "ext_ingress" {
  type = list(number)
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

variable "vpc_id" {
  type = string
}

variable "bastion_admin_cidrs" {
  type = list(string)
}

variable "enable_bastion" {
  type    = bool
  default = false
}

variable "name_prefix" {
  type    = string
  default = ""
}

variable "environment" {
  type        = string
  description = "the environment"
}