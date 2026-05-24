# iac-terraforms

Reusable Terraform modules organised by complexity level: atoms, molecules, and cells.

## Purpose

This folder is the **module library** — composable, well-tested Terraform building blocks that factories consume via Cells. Modules here know nothing about pipelines, accounts, or orchestration. They are pure infrastructure definitions.

Every module at every level **must** include a copy of `tf-label/exports/context.tf` and use `module.this` for naming and tagging.

## Structure

```
iac-terraforms/
├── atoms/          ← Single-resource modules (1 AWS resource)
├── molecules/      ← Opinionated patterns (2-5 atoms wired together)
└── cells/          ← Deployable stacks (compositions of molecules)
```

## Levels

| Level | Scope | Naming Convention | Example |
|-------|-------|-------------------|---------|
| **Atom** | One resource | `tf-atom-<resource>-aws` | `aws-iam-role` — single IAM role with trust policy |
| **Molecule** | Small composition | `tf-molecule-<pattern>-aws` | `secure-s3` — bucket + KMS + policy + lifecycle |
| **Cell** | Full stack | `tf-cell-<purpose>-aws` | `network-foundation` — vpc-standard + endpoints + TGW |

## Composition Rules

- Cell references ONLY Molecules (never atoms directly)
- Molecule references ONLY Atoms
- Factory references ONLY Cells
- No skipping levels

## Module Structure (all levels)

```
<module-name>/
├── context.tf      ← copied from tf-label/exports/context.tf (REQUIRED)
├── main.tf         ← resource/module definitions
├── variables.tf    ← module-specific variables
├── outputs.tf
└── versions.tf
```

## Available Atoms

| Module | Description |
|--------|-------------|
| `atoms/aws-iam-role` | IAM role with configurable trust policy and managed policy attachments |

## Usage

Referenced from Cells (or Molecules) via relative path:

```hcl
module "my_role" {
  source  = "../atoms/aws-iam-role"
  context = module.this.context

  role_name   = "app-role"
  description = "Application role"
  assume_role_statements = [...]
}
```

## Design Principles

- **No backend config** — modules never declare backends; that's the Factory's job
- **No provider config** — modules inherit providers from the caller
- **context.tf required** — every module uses tf-label for naming and tagging
- **Testable in isolation** — each module works standalone with `terraform plan`
- **Semantic versioned** — released via git tags
