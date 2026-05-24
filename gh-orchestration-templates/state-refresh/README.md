# State Refresh — Reusable Workflow Template

## Purpose

Syncs Terraform state files with actual cloud resources across all target accounts without making any infrastructure changes. Detects and records out-of-band modifications.

## When to Use

- After manual console changes that need state awareness
- Before running drift detection (ensures state is current)
- As a periodic hygiene task (weekly/monthly)

## Usage

```yaml
jobs:
  refresh:
    uses: ./.github/workflows/state-refresh.yml
    with:
      accounts_file: business-stream-platforms/<stream>/<factory>/accounts.yml
      terraform_dir: business-stream-platforms/<stream>/<factory>/terraform
      factory_name: iam-factory
    secrets: inherit
```
