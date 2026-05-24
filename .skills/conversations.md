# Conversations Log

## Session 1 — Architecture Design & Foundations

### Step 1: Defined the Core Infrastructure Model

Established the multi-dimensional infrastructure matrix:

- **Environment = AWS Account** (not Terraform workspace)
- **Dimensions:** Department × Account × Region × Scope (global vs regional)
- **Departments:** AI, Accounting (expandable)
- **Accounts per department:** dev, uat, prod (each a separate AWS account)
- **Regions per account:** eu-west-1 (workloads), eu-west-2 (ALB/EC2), us-east-1 (CloudFront/ACM/IAM global)

### Step 2: Designed the S3 State Topology

Chose S3 key namespaces over Terraform CLI workspaces:

```
all-states-bucket/
├── [Account]-global-us-east-1/workspace/
│   ├── iam-factory/terraform.tfstate
│   ├── fms-factory/terraform.tfstate
│   └── acm-factory/terraform.tfstate
├── [Account]-[region]/workspaces/
│   ├── dev/terraform.tfstate
│   ├── uat/terraform.tfstate
│   └── subsystem/x/terraform.tfstate
└── ORG-prod-global-us-east-1/
```

**Key decisions:**
- S3 native locking (no DynamoDB — newer Terraform supports this)
- Backend key = the real orchestration unit
- Each state file = independent parallel execution target

### Step 3: Designed the Pipeline Fan-Out Model

Factory pipelines iterate over targets filtered by dimension:

```
FOR each factory:
    SELECT targets from registry
    FILTER by rules (scope, region, environment)
    PARALLEL terraform plan
    AGGREGATE results
    APPROVE
    PARALLEL terraform apply
```

**Factory examples:**
- IAM Factory → targets `*-global-us-east-1` only
- Certificate Factory → targets `*-us-east-1` (regional ACM)
- App Factory → targets all accounts × all regions

### Step 4: Established the Metadata Registry Concept

Single source of truth for pipeline targeting — `accounts.yml`:

```yaml
accounts:
  - account_id: "111111111111"
    name: "ai-dev"
    project: "platform-ai"
    department: "AI"
    environment: "dev"
    region: "eu-west-1"
    cost_centre: "CC-1001"
    owner_team: "platform-engineering"
    criticality: "low"
```

Pipelines read this file to discover and filter targets.

### Step 5: Built the Bootstrap Layer

Created `aws-org-foundation/bootstrap/`:

- **github-oidc.tf** — GitHub OIDC provider + `GitHubActionsPipelineRole` (assumed via OIDC, no long-lived keys)
- **state-bucket.tf** — Centralised S3 bucket (versioned, KMS-encrypted, public access blocked)
- **Pipeline permissions** — state bucket access + `sts:AssumeRole` into `TerraformExecutionRole` in any member account

### Step 6: Iterated on Cross-Account IAM Patterns (A → B → C → Terragrunt)

Explored 4 progressively mature approaches for deploying `TerraformExecutionRole` into member accounts:

| Pattern | Approach | Pros | Cons |
|---------|----------|------|------|
| **A** | Bare Terraform, hardcoded | Simple | No scaling, no conditions |
| **B** | Same as A (comparison baseline) | — | Same limitations |
| **C** | YAML-driven (`accounts.yml`) + `aws:PrincipalOrgID` condition | Metadata registry, security condition | Still needs pipeline iteration logic |
| **Terragrunt** | Root `terragrunt.hcl` + per-account child configs inheriting `_module/` | DRY, auto-generates backend keys & provider assume_role | Terragrunt dependency |

**Winner for production:** Pattern C (YAML-driven) for pipeline orchestration, Terragrunt variant as alternative for teams comfortable with Terragrunt.

### Step 7: Created IAM Factory Role Definition

`aws-iam-factory/app-ai-role.yml` — declarative role definition consumed by the IAM Factory pipeline:

```yaml
role_name: app-ai-role-dev
description: app-ai-role for the new AI accounts
target_accounts:
  - "1111111"  # AI_DEV
  - "2222222"  # AI_PROD
  - "34343434" # AI_UAT
```

---

## Session 2 — Restructuring into Three Pillars

### Step 8: Restructured into gh-orchestration-templates / iac-terraforms / platforms

Reorganised the entire workspace into three top-level concerns:

- **`gh-orchestration-templates/`** — Reusable GitHub Actions workflow templates (the "how")
- **`iac-terraforms/`** — Terraform module library: atoms / molecules / cells (the "what")
- **`platforms/`** — Composition layer where templates + modules produce real infrastructure (the "where")

Removed old top-level factory placeholders (`aws-iam-factory/`, `aws-acm-factory/`, `aws-kms-factory/`, `aws-route53-factory/`, `aws-s3-factory/`, `tf-atoms-molecules/`).

Removed `cross-account-iams-A/`, `cross-account-iams-B/`, and `cross-account-iams-terragrunt/` (kept C as the production reference pattern).

### Step 9: Created Orchestration Templates

Built 5 reusable workflow templates:

| Template | Purpose |
|----------|---------|
| `factory-fan-out` | YAML-driven parallel plan/apply across accounts (Option-C) |
| `state-refresh` | Sync Terraform state with actual cloud resources |
| `drift-detection` | Detect config drift, raise GitHub issues |
| `scheduled-tasks` | Cron-triggered multi-task scheduler |
| `platform-bot` | ChatOps slash commands (`/plan`, `/apply`, `/drift`, `/lock`, `/status`) |

### Step 10: Created IAM Atom Module

Built `iac-terraforms/atoms/aws-iam-role/` — a single-resource module for IAM roles with configurable trust policy and managed policy attachments.

### Step 11: Created Sample Platform Composition

Built `platforms/sample-platform/aws-iam-factory/` composing:
- The `factory-fan-out` workflow template
- The `aws-iam-role` atom module
- An `accounts.yml` targeting AI dev/uat/prod accounts

---

## State After Session 2

```
architecture/
├── gh-orchestration-templates/          ← Reusable workflow templates
│   ├── factory-fan-out/
│   ├── state-refresh/
│   ├── drift-detection/
│   ├── scheduled-tasks/
│   └── platform-bot/
│
├── iac-terraforms/                      ← Terraform module library
│   └── atoms/
│       └── aws-iam-role/
│
├── business-stream-platforms/           ← Business streams (real deployments)
│   └── sample-stream/
│       ├── aws-iam-factory/             ← IAM roles across accounts
│       └── aws-org-foundation/          ← Bootstrap + cross-account IAMs
│           ├── bootstrap/
│           └── cross-account-iams-C/
│
├── .skills/conversations.md             ← This file
└── (conventions.md, next.md removed in Session 3)
```

---

---

## Session 3 — Consolidation & Documentation (2026-05-24)

### Step 12: Renamed Folder from PESP-architecture to architecture

Folder renamed to `PlatformStackPulse/architecture/` for clarity.

### Step 13: Created Consolidated README.md

Combined content from:
- `legacy-terraform/01-learnings.md` (PETM/PSF/SOLUTIONS codebase analysis)
- `legacy-terraform/02-ai-agent-skill.md` (module template skill)
- `legacy-terraform/03-implementation-plan.md` (template file-by-file plan)
- `legacy-terraform/04-review-architecture.md` (atom/molecule/cell/factory/orchestrator vision)
- `conventions.md` (state topology & pipeline targeting design)
- `next.md` (architecture digest)
- `tf-label` module (naming & tagging via context propagation)
- All `gh-orchestration-templates/` READMEs
- All `platforms/` READMEs

Into a single `architecture/README.md` with 4 sections:

| Section | Content |
|---------|---------|
| **A: Terraform Conventions** | Atom, molecule, cell, factory, network-layer, platform-layer, service-layer definitions + tf-label context chaining + relationship diagram + S3 state layout |
| **B: GitHub Orchestration** | Factory fan-out (Option-C), drift detection, state refresh, scheduled tasks, platform bot, OIDC auth, rejected approaches |
| **C: Platforms** | What a platform is, folder structure, accounts.yml metadata registry, multi-account model |
| **D: .skills** | Purpose, current files, how AI agents use them, when to add new ones |

### Step 14: Removed Redundant Files

Removed `conventions.md` and `next.md` — their content is now fully captured in `README.md`.

**Key architectural decisions preserved:**
- S3 native locking (no DynamoDB) — newer Terraform
- Backend key namespaces over Terraform CLI workspaces
- YAML + GitHub Actions matrix (Option-C) over Terragrunt or bash/jq
- `tf-label` context propagation through all layers
- Multi-dimensional matrix: Department × Account × Region × Scope × Version/Subsystem

---

## Current State After Session 3

```
architecture/
├── README.md                            ← Consolidated architecture document (4 sections)
├── .skills/                             ← AI agent skills + conversation logs
│   └── conversations.md                 ← This file
├── gh-orchestration-templates/          ← Reusable workflow templates
│   ├── factory-fan-out/
│   ├── state-refresh/
│   ├── drift-detection/
│   ├── scheduled-tasks/
│   └── platform-bot/
├── iac-terraforms/                      ← Terraform module library
│   └── atoms/
│       └── aws-iam-role/
└── business-stream-platforms/           ← Business streams
    └── sample-stream/
        ├── aws-iam-factory/
        └── aws-org-foundation/
            ├── bootstrap/
            └── cross-account-iams-C/
```

---

## Ready For Next Action

Pending areas to build:
1. Add more atoms — `aws-acm-certificate`, `aws-kms-key`, `aws-s3-bucket`, `aws-route53-zone`
2. Add molecules — composed patterns (e.g. secure-s3, rds-standard, ecs-service-standard)
3. Add cells — full stack compositions (network-foundation, backend-api-stack, data-lake-storage)
4. Add more factories under `business-stream-platforms/sample-stream/`
5. Build out the platform-bot ChatOps integration
6. Add `context.tf` to the existing `aws-iam-role` atom

---

## Session 4 — Architecture Model Revision & Cleanup (2026-05-24)

### Step 15: Redefined the Composition Hierarchy

Major architectural revision — changed the role of **Cell** and **Factory**:

| Component | OLD Definition | NEW Definition |
|-----------|---------------|----------------|
| **Cell** | Execution engine (init/plan/apply) | Opinionated Terraform module (composition of Molecules). Also called a "Stack" |
| **Factory** | Fan-out orchestration only | Full orchestration + execution engine. Owns init/plan/apply, backend config, account targeting |
| **Layers** | Network / Platform / Service (infra concepts) | Factory Layers — logical classification of factories by domain concern |

**Key insight:** Atom, Molecule, and Cell are ALL Terraform modules. Only Factory handles execution.

**Strict composition rules established:**
- Cell → references ONLY Molecules (never atoms directly)
- Molecule → references ONLY Atoms
- Factory → references ONLY Cells (the module to execute)

### Step 16: Added Factory Layers with Deployment Ordering

Defined 6 factory layers with explicit ordering:

1. **Bootstrapping Factory Layer** — OIDC, pipeline roles, state bucket (variants: A=multi-account org, B=single account)
2. **Network Factory Layer** — VPC, TGW, DNS
3. **Infrastructure Factory Layer** — IAM, FMS, GuardDuty, SCPs, backup
4. **Platform Factory Layer** — EKS, RDS, ECS, ElastiCache
5. **Application Factory Layer** — Lambda, CloudFront, ECS tasks
6. **Workload-specific Layer** — custom workloads mixing multiple concerns

### Step 17: Established tf-label context.tf Convention

Hard convention: ALL atoms, molecules, and cells **must** include a copy of `tf-label/exports/context.tf` in their module root. This provides:
- `module "this"` block for naming/tagging
- `var.context` for chaining between levels
- All individual label variables

Factory does NOT include context.tf — it injects context values when calling the Cell.

### Step 18: Renamed "Platforms" to "Business Stream Platforms"

Reframed the concept: a business stream is a team/domain that builds products and uses the architecture to deliver them.

- Renamed Section C: "Platforms" → "Business Stream Platforms"
- Renamed folder: `platforms/` → `business-stream-platforms/`
- Renamed `sample-platform/` → `sample-stream/`
- Updated all path references across README.md and sub-READMEs

### Step 19: Final Cleanup for Publication

Removed stale files:
- `aws-org-foundation/.github/workflows/cross-account-iams.yml` — Terragrunt-based workflow (rejected pattern, Option-C kept)
- `aws-org-foundation/control-policies/` — empty directory

Updated all files with stale references:
- All `gh-orchestration-templates/` READMEs — `platforms/` → `business-stream-platforms/`
- `iac-terraforms/README.md` — added composition rules, context.tf requirement, naming conventions
- `iam-factory.yml` workflow — updated trigger paths
- `cross-account-iams-C` workflow — replaced `PESP-architecture/` with current paths

---

## Current State — Publication Ready

```
architecture/
├── README.md                            ← Main architecture document (4 sections)
├── .skills/
│   └── conversations.md                 ← This file (decision log)
├── gh-orchestration-templates/          ← Reusable workflow templates
│   ├── factory-fan-out/
│   ├── drift-detection/
│   ├── state-refresh/
│   ├── scheduled-tasks/
│   └── platform-bot/
├── iac-terraforms/                      ← Module library (atoms → molecules → cells)
│   └── atoms/
│       └── aws-iam-role/
└── business-stream-platforms/           ← Business streams (teams delivering products)
    └── sample-stream/
        ├── aws-iam-factory/
        └── aws-org-foundation/
            ├── bootstrap/
            └── cross-account-iams-C/
```
