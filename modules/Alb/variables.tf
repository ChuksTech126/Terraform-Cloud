variable "internal" {
  type = bool
}
variable "alb_type" {
  type = string
}

variable "security_group" {
  type = string
}

variable "subnets" {
  type = list(string)
}

variable "vpc_id" {
  type = string
}

variable "name" {
  type = string
}

variable "certificate_arn" {
  type    = string
  default = null
}

variable "zone_id" {
  type    = string
  default = null
}

variable "health_check_path" {
  type    = string
  default = "/"
}

variable "health_check_matcher" {
  type    = string
  default = "200"
}

variable "manage_dns" {
  type    = bool
  default = true
  validation {
    condition = !var.manage_dns || (
      var.zone_id != null &&
      var.tooling_hostname != null &&
      var.wordpress_hostname != null
    )
    error_message = "Set zone_id, tooling_hostname, and wordpress_hostname when manage_dns is enabled."
  }
}

variable "tooling_hostname" {
  type    = string
  default = null
}

variable "wordpress_hostname" {
  type    = string
  default = null
}
variable "enable_https" {
  type    = bool
  default = false
}

variable "environment" {
  type        = string
  description = "the environment"
}
