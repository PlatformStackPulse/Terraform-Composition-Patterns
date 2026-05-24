variable "target_account_id" {
  description = "AWS account ID where the role is being created (injected by pipeline)"
  type        = string
}

variable "role_name" {
  description = "Name of the IAM role to create"
  type        = string
  default     = "app-ai-role"
}

variable "role_description" {
  description = "Description of the IAM role"
  type        = string
  default     = "Application role for AI workloads"
}

variable "managed_policy_arns" {
  description = "Managed policies to attach"
  type        = list(string)
  default     = []
}
