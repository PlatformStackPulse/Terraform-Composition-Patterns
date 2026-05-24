# Factory Fan-Out — Reusable Workflow Template (Option-C)

## Pattern

```
accounts.yml → Discover → Parallel Plan → Approve → Parallel Apply
```

## How It Works

1. **Discover** — Reads `accounts.yml` metadata registry, filters by scope/environment
2. **Plan** — Fans out `terraform plan` in parallel across all matching targets (max 10)
3. **Apply** — Fans out `terraform apply` in parallel (max 5), gated by GitHub environment protection rules

## Usage

Reference this reusable workflow from any factory pipeline:

```yaml
jobs:
  deploy:
    uses: <org>/<repo>/.github/workflows/factory-fan-out.yml@main
    with:
      accounts_file: accounts.yml
      terraform_dir: terraform/
      factory_name: iam-factory
      scope_filter: global
      apply: true
    secrets: inherit
```

## Required Repository Variables

| Variable | Description |
|----------|-------------|
| `PIPELINE_ROLE_ARN` | ARN of the GitHubActionsPipelineRole in the org account |
| `STATE_BUCKET` | Name of the centralised S3 state bucket |
| `STATE_REGION` | Region of the state bucket |

## State Key Convention

```
<account_id>-global-us-east-1/workspace/<factory_name>/terraform.tfstate
```
