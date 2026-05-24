output "role_arn" {
  description = "ARN of the created IAM role"
  value       = module.app_ai_role.role_arn
}

output "role_name" {
  description = "Name of the created IAM role"
  value       = module.app_ai_role.role_name
}
