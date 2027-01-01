variable "rds" {
  type = string

  validation {
    condition     = lower(trimspace(trim(var.rds, "\""))) == "mysql"
    error_message = "rds must be mysql; do not include quote characters in the value."
  }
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