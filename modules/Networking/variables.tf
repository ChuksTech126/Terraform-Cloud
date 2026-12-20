variable "vpc_cidr" {
  description = "a major network"
  type        = string
}

variable "availability_zone_count" {
  description = "Number of availability zones and public/private subnet pairs (2-8)."
  type        = number
  validation {
    condition     = var.availability_zone_count >= 2 && var.availability_zone_count <= 8 && floor(var.availability_zone_count) == var.availability_zone_count
    error_message = "availability_zone_count must be a whole number between 2 and 8."
  }
}

variable "environment" {
  type        = string
  description = "the environment"
}