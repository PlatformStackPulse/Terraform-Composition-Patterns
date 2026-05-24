output "state_bucket_name" {
  value = aws_s3_bucket.state.bucket
}

output "state_bucket_arn" {
  value = aws_s3_bucket.state.arn
}

output "pipeline_role_arn" {
  value       = aws_iam_role.pipeline.arn
  description = "Set this as PIPELINE_ROLE_ARN in GitHub repo variables"
}

output "github_oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.github.arn
}
