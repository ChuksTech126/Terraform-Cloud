variable "rds" {
  type = string
}

variable "rds_port" {
  type = number
}

variable "identifier" {
  type = string
}

variable "kms_alias" {
  type = string
}

variable "final_snapshot_identifier" {
  type = string
}

variable "data_SG_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "environment" {
  type        = string
  description = "the environment"
}