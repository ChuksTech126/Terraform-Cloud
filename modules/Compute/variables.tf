variable "ami_id" {
  type = string
}

variable "enable_bastion" {
  type    = bool
  default = false
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "security_group" {
  type = string
}

variable "keypair" {
  type    = string
  default = null
}

variable "user_data" {
  type    = string
  default = ""
}

variable "subnet_id" {
  type = string
}

variable "environment" {
  type        = string
  description = "the environment"
}

variable "instance_profile_name" {
  type    = string
  default = null
}