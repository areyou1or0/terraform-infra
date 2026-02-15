variable "name" {
  description = "Base name used for tagging AWS resources"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
}

variable "public_subnets" {
  description = "Map of public subnet AZs to CIDRs"
  type        = map(string)
}

variable "private_subnets" {
  description = "Map of private subnet AZs to CIDRs"
  type        = map(string)
}
