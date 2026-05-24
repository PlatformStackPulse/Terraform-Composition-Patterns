# Business Stream Platforms

Where business streams consume the architecture (orchestration templates + Terraform modules) to deliver their products to the world.

## Purpose

Each subfolder represents a **business stream** — a team or domain that builds products. Within each stream, **factories** combine:

1. A **pipeline workflow** (from `gh-orchestration-templates/`) — the "how to deploy"
2. A **Cell** (Terraform module from `iac-terraforms/cells/`) — the "what to deploy"
3. An **accounts.yml** metadata registry — the "where to deploy"

## Structure

```
business-stream-platforms/
└── <stream-name>/
    └── <factory-name>/
        ├── .github/workflows/<factory>.yml   ← Calls reusable workflow template
        ├── accounts.yml                      ← Target registry (single source of truth)
        └── terraform/                        ← Factory's terraform root (calls a Cell module)
            ├── main.tf                       ← module "cell" { source = "...cells/<cell>" }
            ├── variables.tf
            ├── providers.tf
            └── versions.tf
```

## Available Streams

| Stream | Component | Description |
|--------|-----------|-------------|
| `sample-stream` | `aws-iam-factory` | Creates IAM roles across AI dev/uat/prod accounts |
| `sample-stream` | `aws-org-foundation/bootstrap` | GitHub OIDC, pipeline role, centralised state bucket |
| `sample-stream` | `aws-org-foundation/cross-account-iams-C` | TerraformExecutionRole deployed to member accounts (Option-C pattern) |

## How It Works

```
accounts.yml  →  gh-orchestration-templates (fan-out)  →  Cell module (from iac-terraforms/cells/)
   (where)                  (how)                                  (what)
```

1. Push to `business-stream-platforms/<stream>/<factory>/` triggers the factory workflow
2. Workflow calls the reusable fan-out template
3. Template reads `accounts.yml`, builds a parallel matrix
4. Each matrix job runs `terraform plan/apply` against one target account
5. Terraform code calls a Cell which composes molecules/atoms from `iac-terraforms/`

## Design Principles

- **One factory per concern** — IAM factory, ACM factory, VPC factory, etc.
- **Self-contained** — each factory carries its own accounts.yml and workflow
- **Composable** — factories are independent; adding a new one doesn't affect others
- **Blast-radius controlled** — each account gets its own state file, failures are isolated
- **Cell-based** — factories call Cells (not raw atoms/molecules directly)
