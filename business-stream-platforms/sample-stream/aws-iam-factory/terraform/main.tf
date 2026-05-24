# -----------------------------------------------------
# IAM Factory — Composes the aws-iam-role atom module
# to create roles across all target accounts.
#
# This is the Terraform code that the factory-fan-out
# workflow executes per target account.
# -----------------------------------------------------

module "app_ai_role" {
  source = "../../../iac-terraforms/atoms/aws-iam-role"

  role_name   = var.role_name
  description = var.role_description

  assume_role_statements = [
    {
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }
  ]

  managed_policy_arns = var.managed_policy_arns

  tags = {
    Factory     = "iam-factory"
    Department  = "AI"
    Environment = terraform.workspace
  }
}
