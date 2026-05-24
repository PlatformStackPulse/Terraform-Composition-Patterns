provider "aws" {
  region = var.state_bucket_region

  default_tags {
    tags = {
      ManagedBy = "terraform"
      Component = "org-foundation-bootstrap"
    }
  }
}
