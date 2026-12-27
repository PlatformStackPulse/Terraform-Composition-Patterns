---
name: terraform-atom
description: Write or change a Terraform atom, a module with exactly one AWS resource, validated inputs, safe outputs and unit tests. Use for any repository named tf-atom-<resource>-aws.
---

# Terraform atom

An atom is one AWS resource in its own repository, named `tf-atom-<resource>-aws`. It never decides what the resource is for. That decision belongs to a molecule.

## Before you start

1. Check that no atom exists for this resource. Search a list of all repositories, because a guessed name that returns 404 proves only that the guess was wrong:

   ```sh
   gh repo list PlatformStackPulse --limit 500 --json name --jq '.[].name' | grep -i iam
   ```

2. Name the molecule that will use it. If there is none, stop and say so: no atom without a molecule.

## Files

| File | Content |
|---|---|
| `context.tf` | Full copy of `exports/context.tf` from [tf-label](https://github.com/PlatformStackPulse/tf-label): the `module "this"` block and all its variables. Never edit it. |
| `main.tf` | One resource, named `this` |
| `locals.tf` | `enabled` and `tags`, read from the context |
| `variables.tf` | Only this atom's own inputs, with validation |
| `outputs.tf` | Outputs that return `null` when the atom is disabled |
| `versions.tf` | Minimum Terraform and provider versions |
| `examples/complete/` | One working example |
| `tests/unit/` | Tests with a mock provider |

## Rules

1. **One resource**, always named `this`.
2. **It can be switched off**: `count = module.this.enabled ? 1 : 0`.
3. **Name and tags come from the context**: `module.this.id` and `module.this.tags`. Leave out `tags` if the resource does not support them.
4. **Outputs never fail**: wrap each one in `try(..., null)`.
5. **No data sources, no `depends_on`, no provider block.** Everything comes in as an input.
6. **Validate every input that has a known format or range.** Write an error message that says what is allowed.
7. **Do not reuse names from `context.tf`**: `context`, `enabled`, `namespace`, `tenant`, `environment`, `stage`, `name`, `delimiter`, `attributes`, `labels_as_tags`, `tags`, `label_order`, `regex_replace_chars`, `id_length_limit`, `label_key_case`, `label_value_case`, `descriptor_formats`. If AWS uses one of these words, add a prefix, such as `metric_namespace`.
8. **Do not add a purpose.** A default such as "for Lambda" belongs in a molecule.
9. **Output only attributes that the provider documents.** `try` hides a misspelled or missing attribute, so check the name first.
10. **Never rename or move `this` in a released atom without a `moved` block.** Without one, users see a plan that destroys and recreates a live resource.

Useful validation patterns:

| Input | Condition |
|---|---|
| ARN | `can(regex("^arn:aws[a-z-]*:iam::", var.role_arn))` |
| One of a few values | `contains(["GET", "POST"], var.method)` |
| Range | `var.timeout >= 1 && var.timeout <= 900` |
| JSON | `can(jsondecode(var.policy))` |
| Not empty | `length(var.name_list) > 0` |

## Pattern

```hcl
# locals.tf
locals {
  enabled = module.this.enabled
  tags    = module.this.tags
}

# main.tf
resource "aws_iam_role" "this" {
  count = local.enabled ? 1 : 0

  name                 = module.this.id
  assume_role_policy   = var.assume_role_policy
  max_session_duration = var.max_session_duration
  tags                 = local.tags
}

# variables.tf
variable "assume_role_policy" {
  description = "Trust policy as a JSON string."
  type        = string

  validation {
    condition     = can(jsondecode(var.assume_role_policy))
    error_message = "assume_role_policy must be valid JSON."
  }
}

variable "max_session_duration" {
  description = "Maximum session length in seconds (3600-43200)."
  type        = number
  default     = 3600

  validation {
    condition     = var.max_session_duration >= 3600 && var.max_session_duration <= 43200
    error_message = "max_session_duration must be between 3600 and 43200."
  }
}

# outputs.tf
output "enabled" {
  description = "Whether the module is enabled."
  value       = local.enabled
}

output "role_name" {
  description = "Name of the IAM role."
  value       = try(aws_iam_role.this[0].name, null)
}

output "role_arn" {
  description = "ARN of the IAM role."
  value       = try(aws_iam_role.this[0].arn, null)
}
```

## Tests

Use `mock_provider "aws" {}` and `command = plan`, so no AWS account is needed. Cover at least:

- enabled: the name equals the tf-label ID;
- disabled: every output except `enabled` is `null`;
- each validation: a bad value fails, checked with `expect_failures`.

```hcl
# tests/unit/main_test.tftest.hcl
mock_provider "aws" {}

variables {
  namespace          = "eg"
  stage              = "test"
  name               = "thing"
  assume_role_policy = "{}"
}

run "creates_when_enabled" {
  command = plan
  assert {
    condition     = output.role_name == "eg-test-thing"
    error_message = "The role name must equal the tf-label ID."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables { enabled = false }
  assert {
    condition     = output.role_name == null && output.role_arn == null
    error_message = "Outputs must be null when the atom is disabled."
  }
}

run "rejects_a_long_session" {
  command = plan
  variables { max_session_duration = 50000 }
  expect_failures = [var.max_session_duration]
}
```

## Check before you finish

```sh
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
tflint
terraform test -test-directory=tests/unit
trivy config . --severity HIGH,CRITICAL
terraform-docs markdown table --output-file README.md --output-mode inject .
```

Read the test output and confirm that the number of tests is not zero. `terraform test -filter` expects a file: with a folder it runs nothing and still succeeds. Record a reason beside every scanner finding that you ignore.

The usage example in the README must point to a release tag that contains the real code. Mock tests do not prove that real permissions work, so say that a sandbox test is still needed.
