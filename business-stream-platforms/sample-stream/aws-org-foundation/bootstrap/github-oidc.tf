# -----------------------------------------------------
# GitHub OIDC Provider — allows GitHub Actions to authenticate
# without long-lived AWS credentials
# -----------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = ["sts.amazonaws.com"]

  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}

# -----------------------------------------------------
# Pipeline Role — assumed by GitHub Actions via OIDC
# This is the role referenced as PIPELINE_ROLE_ARN in workflows
# -----------------------------------------------------
resource "aws_iam_role" "pipeline" {
  name        = "GitHubActionsPipelineRole"
  description = "Role assumed by GitHub Actions to run Terraform factory pipelines"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = "repo:${var.github_org}/${var.github_repo}:*"
          }
        }
      }
    ]
  })
}

# Allow pipeline role to access the state bucket
resource "aws_iam_role_policy" "pipeline_state_access" {
  name = "TerraformStateAccess"
  role = aws_iam_role.pipeline.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.state.arn,
          "${aws_s3_bucket.state.arn}/*"
        ]
      }
    ]
  })
}

# Allow pipeline role to assume TerraformExecutionRole in member accounts
resource "aws_iam_role_policy" "pipeline_assume_member_roles" {
  name = "AssumeMemberAccountRoles"
  role = aws_iam_role.pipeline.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "sts:AssumeRole"
        Resource = "arn:aws:iam::*:role/TerraformExecutionRole"
      }
    ]
  })
}
