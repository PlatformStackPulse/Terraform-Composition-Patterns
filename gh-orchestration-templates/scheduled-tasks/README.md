# Scheduled Tasks — Reusable Workflow Template

## Purpose

Orchestrates recurring platform maintenance tasks on a cron schedule. Supports multiple task types through a single workflow interface.

## Available Tasks

| Task | Description |
|------|-------------|
| `drift-detection` | Runs `terraform plan -detailed-exitcode` to find drift |
| `state-refresh` | Runs `terraform apply -refresh-only` to sync state |
| `tag-audit` | Checks for untagged resources using Resource Groups Tagging API |
| `custom` | Executes any custom script with AWS credentials and target context |

## Usage

### Caller workflow with cron schedule:

```yaml
name: Weekly Drift Check

on:
  schedule:
    - cron: "0 6 * * 1"  # Every Monday at 06:00 UTC
  workflow_dispatch: {}

jobs:
  drift:
    uses: ./.github/workflows/scheduled-tasks.yml
    with:
      task: drift-detection
      accounts_file: business-stream-platforms/sample-stream/aws-iam-factory/accounts.yml
      terraform_dir: business-stream-platforms/sample-stream/aws-iam-factory/terraform
      factory_name: iam-factory
      cron_label: weekly-drift
    secrets: inherit
```

### Custom script example:

```yaml
jobs:
  cleanup:
    uses: ./.github/workflows/scheduled-tasks.yml
    with:
      task: custom
      accounts_file: business-stream-platforms/sample-stream/aws-iam-factory/accounts.yml
      custom_script: scripts/cleanup-old-snapshots.sh
    secrets: inherit
```

## Environment Variables (Custom Task)

Custom scripts receive:

| Variable | Description |
|----------|-------------|
| `TARGET_ACCOUNT_ID` | AWS account ID of the current target |
| `TARGET_NAME` | Friendly name from accounts.yml |
| `TARGET_ENVIRONMENT` | dev / uat / prod |
| `TARGET_REGION` | Primary region of the target |
