# -----------------------------------------------------
# Atom: IAM Role
# Creates a single IAM role with configurable trust policy
# and managed policy attachments.
# -----------------------------------------------------
resource "aws_iam_role" "this" {
  name        = var.role_name
  description = var.description

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = var.assume_role_statements
  })

  max_session_duration = var.max_session_duration

  tags = merge(var.tags, {
    RoleName = var.role_name
  })
}

resource "aws_iam_role_policy_attachment" "managed" {
  for_each = toset(var.managed_policy_arns)

  role       = aws_iam_role.this.name
  policy_arn = each.value
}
