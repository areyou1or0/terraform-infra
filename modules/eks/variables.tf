variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version for the cluster"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for the EKS cluster"
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for worker nodes"
  type        = list(string)
}

variable "public_access" {
  description = "Whether to enable public API access"
  type        = bool
  default     = false
}

variable "private_access" {
  description = "Whether to enable private API access"
  type        = bool
  default     = true
}

variable "enable_irsa" {
  description = "Enable OIDC and IRSA for the cluster"
  type        = bool
  default     = true
}

variable "enabled_log_types" {
  description = "Control plane logs to enable"
  type        = list(string)
  default     = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
}

variable "secrets_kms_key_arn" {
  description = "ARN of the KMS key for secrets encryption"
  type        = string
}
