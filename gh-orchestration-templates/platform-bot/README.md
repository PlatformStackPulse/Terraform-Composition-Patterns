# Platform Bot — Reusable Workflow Template

## Purpose

GitHub bot that responds to slash commands in issues/PRs to trigger common platform operations without leaving the conversation context.

## Supported Commands

| Command | Description |
|---------|-------------|
| `/plan <factory>` | Trigger terraform plan for a factory across all targets |
| `/apply <factory>` | Trigger terraform apply (gated by environment protection) |
| `/drift <factory>` | Run drift detection |
| `/refresh <factory>` | Refresh terraform state |
| `/lock <factory> <account>` | Lock deployments for an account |
| `/unlock <factory> <account>` | Unlock deployments |
| `/status` | Show platform pipeline status summary |

## Usage

### Caller workflow (in the platform repo):

```yaml
name: Platform Bot

on:
  issue_comment:
    types: [created]

jobs:
  bot:
    uses: ./.github/workflows/platform-bot.yml
    with:
      platforms_dir: business-stream-platforms
    secrets: inherit
```

## How It Works

1. User comments `/plan iam-factory` on an issue or PR
2. Bot parses the command and validates it
3. Bot acknowledges with a comment
4. Bot triggers the corresponding factory workflow via `workflow_dispatch`
5. Results appear in the Actions tab (and optionally posted back as a comment)

## Deployment Locks

`/lock` and `/unlock` use GitHub issue labels as a lightweight lock mechanism:
- Lock label format: `lock:<factory>:<account>`
- Factory workflows should check for lock labels before applying
- Any team member can lock/unlock

## Permissions Required

- `issues: write` — to post comments and manage labels
- `pull-requests: write` — to respond on PRs
- `actions: write` — to trigger workflow dispatches
