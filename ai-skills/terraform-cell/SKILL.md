---
name: terraform-cell
description: Compose Terraform molecules into a cell, the root module that Terraform runs as one deployable unit, driven by a YAML file. Use when adding or changing the terraform/ folder of a factory-<purpose>-aws repository.
---

# Terraform cell

A cell composes molecules for one need. It is the root that Terraform runs, and it lives in the `terraform/` folder of its factory. Move it to its own repository only when a second factory needs the same composition.

## Before you start

1. List the YAML sections that the cell will support, and the molecule for each one. Several sections can share one molecule.
2. Read the `variables.tf` and `outputs.tf` of each molecule. If a molecule is missing, list all repositories to be sure, then write it first with the `terraform-molecule` skill.

## Rules

1. **Compose molecules only.** No raw resources. A direct call to an atom is an exception: use it only when a molecule would add nothing, and record it.
2. **No account ID, no region, no state path in the code.** The pipeline passes them in.
3. **Build the context once**, in `locals.tf`, and pass it to every molecule.
4. **The YAML key is the Terraform key.** Use it in `for_each` and in `attributes`, so removing one entry does not move the others.
5. **A missing section creates nothing**, and `enabled: false` removes one entry.
6. **Pin every molecule to a release tag**: `?ref=vX.Y.Z`. If it has no release yet, use its full commit SHA. Never point to a branch, and check that the tag contains real code, as the `terraform-molecule` skill shows. The cell has one pin for all accounts: raise it once, then apply it in order, such as dev, staging, prod.
7. **Keep the backend block empty** and set `allowed_account_ids`.
8. **Pin Terraform and the provider to exact versions**, and commit `.terraform.lock.hcl`. The lock file pins providers only, not modules.
9. **Key the outputs by the YAML keys.**
10. **Never put a value that changes on every run in a tag**, such as a run number. Every plan would then change every resource, and real changes would be hard to see.

## Pattern

```hcl
# providers.tf
terraform {
  required_version = "= 1.11.3"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }
  backend "s3" {} # the pipeline fills it in
}

provider "aws" {
  region              = var.home_region
  allowed_account_ids = [var.account_id] # stop if this is another account
}

# variables.tf
variable "account_id" {
  description = "Target AWS account ID."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must have 12 digits."
  }
}

variable "home_region" {
  description = "Region for provider requests."
  type        = string
}

variable "environment" {
  description = "Environment name, used in resource names."
  type        = string
}

variable "instance" {
  description = "Name of the input file, without .yml."
  type        = string
}

variable "input_file" {
  description = "Path to a YAML file, for tests only."
  type        = string
  default     = null
}

# locals.tf
locals {
  intent = yamldecode(file(coalesce(var.input_file, "${path.root}/../inputs/${var.instance}.yml")))

  context = {
    namespace   = "psp"
    environment = var.environment
    name        = var.instance
    tags        = { Owner = local.intent.owner, Factory = "factory-iam-aws" }
  }

  # Sections that share one molecule
  roles = merge(
    try(local.intent.service_roles, {}),
    try(local.intent.federated_roles, {}),
  )
}

# main.tf
module "role" {
  source   = "git::https://github.com/PlatformStackPulse/tf-molecule-iam-service-role-aws.git?ref=v1.2.1"
  for_each = { for key, role in local.roles : key => role if try(role.enabled, true) }

  context               = local.context
  attributes            = [each.key]
  definition            = each.value
  federation_account_id = var.account_id
}

# outputs.tf
output "role_arns" {
  description = "Role ARNs by YAML key."
  value       = { for key, role in module.role : key => role.role_arn }
}
```

`merge` silently drops duplicate keys. When sections share a molecule, reject a key that appears in two sections, in the discover script or with a `precondition`.

## Tests

Put the tests in `terraform/tests/` and the YAML fixtures in `terraform/tests/fixtures/`. Use a mock provider and `command = plan`. Check:

- which module instances exist for each YAML section: `toset(keys(module.role))`;
- that `enabled: false` removes only its own entry;
- one full resource name;
- that a bad account ID fails.

If a mock value fails a validation, such as an ARN check, set a valid value with `mock_resource` and `defaults`.

## Changing a cell that is already deployed

- **Renaming or moving a module call** needs a `moved` block. Read the plan anyway: nothing should be destroyed.
- **Renaming a YAML key or an input file** replaces resources, because the name is part of the resource name. An input file name is also part of the state path. Stop and explain this before you do it.
- **Bringing in a resource that already exists** needs an `import` block for exactly one deployment. The name in AWS must already match the name that the cell builds. The plan must show an import and nothing to destroy. Old policies stay attached to an imported role, so list them for the reviewer. Remove the block after the apply.

## Check before you finish

```sh
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
terraform -chdir=terraform test
! grep -nE '^resource ' terraform/*.tf
```

Never run `terraform plan` or `terraform apply` against a real account from your own session. Only the factory's pipeline does that.
