# Drift Detection — Reusable Workflow Template

## Purpose

Detects configuration drift across all target accounts by running `terraform plan` in read-only mode. Reports differences between declared state and actual cloud resources.

## Behaviour

- Runs `terraform plan -detailed-exitcode` per target
- Exit code 2 = drift detected, exit code 0 = no drift
- Uploads drift reports as artifacts
- Optionally creates a GitHub issue with full details

## When to Use

- Scheduled (e.g. daily/weekly) to catch manual console changes
- After incidents to verify nothing was left behind
- Before releases to ensure clean baseline

## Usage

```yaml
jobs:
  drift:
    uses: ./.github/workflows/drift-detection.yml
    with:
      accounts_file: business-stream-platforms/<stream>/<factory>/accounts.yml
      terraform_dir: business-stream-platforms/<stream>/<factory>/terraform
      factory_name: iam-factory
      notify_on_drift: true
    secrets: inherit
```

## Outputs

- GitHub Step Summary with per-account drift status
- Uploaded plan artifacts for drifted accounts
- GitHub issue (optional) with collapsible drift details per account
