# gh-orchestration-templates

Reusable GitHub Actions workflow templates for orchestrating Terraform deployments at scale.

## Purpose

This folder contains **pipeline templates** that implement the fan-out pattern — reading a metadata registry (`accounts.yml`), discovering targets, and executing Terraform plan/apply in parallel across multiple AWS accounts.

These templates are **not executed directly**. They are referenced by business stream factories via `workflow_call`.

## Available Templates

| Template | Pattern | Description |
|----------|---------|-------------|
| `factory-fan-out` | Option-C | YAML-driven parallel fan-out across accounts with scope/environment filtering |
| `state-refresh` | Maintenance | Syncs Terraform state with actual cloud resources (no changes) |
| `drift-detection` | Audit | Detects config drift and raises GitHub issues automatically |
| `scheduled-tasks` | Cron | Multi-task scheduler — drift, refresh, tag audit, or custom scripts |
| `platform-bot` | ChatOps | Slash-command bot for `/plan`, `/apply`, `/drift`, `/lock`, `/status` |

## How Business Streams Use These

A factory workflow references a template like this:

```yaml
jobs:
  deploy:
    uses: ./.github/workflows/factory-fan-out.yml
    with:
      accounts_file: business-stream-platforms/<stream>/aws-iam-factory/accounts.yml
      terraform_dir: business-stream-platforms/<stream>/aws-iam-factory/terraform
      factory_name: iam-factory
```

## Design Principles

- **One template per orchestration pattern** — not per resource type
- **Stateless** — all targeting comes from the caller's `accounts.yml`
- **Parallel-first** — plan fans out at max concurrency, apply is gated and throttled
- **OIDC-only** — no long-lived AWS credentials, GitHub OIDC assumed into pipeline role
