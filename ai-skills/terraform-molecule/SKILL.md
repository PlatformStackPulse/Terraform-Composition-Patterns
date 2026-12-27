---
name: terraform-molecule
description: Compose Terraform atoms into a molecule, a module with one purpose, company standards built in and a small typed input. Use for any repository named tf-molecule-<purpose>-aws.
---

# Terraform molecule

A molecule wires atoms together for one purpose, and makes the decisions that the consumer should not have to make. Its repository is named `tf-molecule-<purpose>-aws`. It is a mix of atoms, or many copies of one atom.

## Before you start

1. Write the purpose in one sentence. If it needs the word "and", you may need two molecules. Count purposes, not atoms.
2. List the atoms and their latest release tags. Read the `variables.tf` and `outputs.tf` of each one. Do not guess an interface from a name. If an atom is missing, write it first with the `terraform-atom` skill.
3. Write the contract:

| Group | Question |
|---|---|
| You must pass | What can only the consumer know? |
| You may change | What is safe to change, and has a good default? |
| Hidden | What does the platform team decide? |

If the consumer has to write a policy document or pass an ARN between two atoms, the contract is wrong.

## Rules

1. **Call atoms only.** No raw resources.
2. **Pass `context = module.this.context` to every atom.** The context already carries `enabled`, so do not pass that separately. Set `attributes` when two atoms would get the same name.
3. **Pin every atom to a release tag**: `?ref=vX.Y.Z`. If the atom has no release yet, use its full commit SHA. Never point to a branch. Do not add a `version` argument: Terraform accepts it only for registry modules.
4. **Validate your own inputs**, on top of what the atoms check. Check rules between fields too, such as "exactly one trust source".
5. **Be secure by default.** Fix the values that must not change inside the molecule. A default that every caller can change is not a guardrail.
6. **Stay safe when disabled.** Atom outputs are `null` then, so guard every string that you build from them: `local.enabled ? "${module.bucket.bucket_arn}/*" : null`. Never fill the gap with a fake ID such as `"disabled"`.
7. **Use `for_each` with stable keys** for repeated atoms. Never use a list index as a key.
8. **No provider block, no account ID, no environment name.**
9. **Switch an optional atom with `count` or `for_each`** on its module block.
10. **Use a `moved` block when you rename a module call**, or change it to `for_each`, in a released molecule.

Use the same files as an atom: `context.tf`, `main.tf`, `locals.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `examples/complete/` and `tests/unit/`.

## Pattern: a mix of atoms

```hcl
# main.tf
module "role" {
  source = "git::https://github.com/PlatformStackPulse/tf-atom-iam-role-aws.git?ref=v1.1.0"

  context            = module.this.context
  assume_role_policy = local.trust_policy # built here, not by the consumer
}

module "policy" {
  source = "git::https://github.com/PlatformStackPulse/tf-atom-iam-policy-aws.git?ref=v1.1.0"

  context = module.this.context
  policy  = local.permissions_policy
}

module "attachment" {
  source = "git::https://github.com/PlatformStackPulse/tf-atom-iam-role-policy-attachment-aws.git?ref=v1.1.0"

  context    = module.this.context
  role_name  = module.role.role_name # output of one atom
  policy_arn = module.policy.policy_arn
}
```

## Pattern: many copies of one atom

```hcl
module "roles" {
  source   = "git::https://github.com/PlatformStackPulse/tf-atom-iam-service-linked-role-aws.git?ref=v1.1.0"
  for_each = module.this.enabled ? var.roles : {}

  context      = module.this.context
  attributes   = [each.key]
  service_name = each.value.service_name
}

output "arns" {
  description = "Role ARNs by key. Empty when disabled."
  value       = { for key, role in module.roles : key => role.arn }
}
```

## Pin only real code

A release tag can exist and still hold no real code. Before you pin a tag, read the module at that tag:

```sh
git clone --quiet --depth 1 --branch v1.1.0 \
  https://github.com/PlatformStackPulse/tf-atom-iam-role-aws.git /tmp/check
grep -nE '^(resource|module) ' /tmp/check/main.tf # must print at least one line
```

## Tests

Use a mock provider and `command = plan`. Cover at least:

- the names that the atoms get;
- the documents that the molecule builds, compared with `jsondecode`;
- each optional part, switched on and off;
- each validation, with `expect_failures`;
- the disabled molecule.

## Check before you finish

Run the same commands as for an atom, and confirm that the number of tests is not zero. Then:

- `grep -nE '^resource ' *.tf` finds nothing.
- Every `source` that points to Git has a release tag or a full commit SHA, and that ref exists on GitHub.
- A clean `terraform init` works after you delete `.terraform/`.
- The README shows the three groups of the contract.

If the design needs a raw resource, do not add it silently. Explain why, and ask for the exception to be recorded.
