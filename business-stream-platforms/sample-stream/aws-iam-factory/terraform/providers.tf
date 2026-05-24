provider "aws" {
  region = "us-east-1"

  assume_role {
    role_arn = "arn:aws:iam::${var.target_account_id}:role/TerraformExecutionRole"
  }

  default_tags {
    tags = {
      ManagedBy = "terraform"
      Factory   = "iam-factory"
    }
  }
}
