variable "name" {
  type        = string
  description = "Prefix name for all resources"
  default     = "hardened"
}

variable "region" {
  type        = string
  default     = "eu-central-1"
}

variable "vpc_cidr" {
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnets" {
  type = map(string)
  default = {
    "eu-central-1a" = "10.0.1.0/24"
    "eu-central-1b" = "10.0.2.0/24"
  }
}

variable "private_subnets" {
  type = map(string)
  default = {
    "eu-central-1a" = "10.0.3.0/24"
    "eu-central-1b" = "10.0.4.0/24"
  }
}

variable "cluster_version" {
  type    = string
  default = "1.30"
}

variable "enabled_log_types" {
  type    = list(string)
  default = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
}

variable "secrets_kms_key_arn" {
  type        = string
  description = "KMS key ARN for EKS secrets encryption"
}

variable "node_instance_type" {
  type    = string
  default = "t3.medium"
}
