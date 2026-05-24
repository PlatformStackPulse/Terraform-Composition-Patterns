variable "state_bucket_name" {
  description = "Name of the centralised Terraform state bucket"
  type        = string
  default     = "all-states-bucket"
}

variable "state_bucket_region" {
  description = "Region for the state bucket"
  type        = string
  default     = "eu-west-1"
}

variable "github_org" {
  description = "GitHub organisation name"
  type        = string
}

variable "github_repo" {
  description = "GitHub repository name that runs factory pipelines"
  type        = string
}
