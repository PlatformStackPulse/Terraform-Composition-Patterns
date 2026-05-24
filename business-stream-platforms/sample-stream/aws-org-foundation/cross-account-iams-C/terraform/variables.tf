terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {}
}

variable "org_account_id" {
  description = "AWS account ID of the organisation/management account"
  type        = string
}

variable "target_account_id" {
  description = "AWS account ID of the member account"
  type        = string
}

variable "pipeline_role_name" {
  description = "Name of the pipeline role in the org account"
  type        = string
  default     = "GitHubActionsPipelineRole"
}

variable "execution_role_name" {
  description = "Name of the execution role to create in the member account"
  type        = string
  default     = "TerraformExecutionRole"
}
