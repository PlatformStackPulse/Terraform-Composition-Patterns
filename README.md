# PlatformStackPulse — Architecture

A multi-account AWS infrastructure platform built on Terraform, following composition patterns (atoms → molecules → cells → factories → layers) with GitHub Actions orchestration and YAML-driven deployment targeting.

---

## Table of Contents

- [Section A: Terraform Conventions](#section-a-terraform-conventions)
- [Section B: GitHub Orchestration & Execution Strategies](#section-b-github-orchestration--execution-strategies)
- [Section C: Business Stream Platforms](#section-c-business-stream-platforms)
- [Section D: .skills](#section-d-skills)

---

## Section A: Terraform Conventions

### The Composition Hierarchy

Infrastructure is decomposed into layers of increasing complexity. Each layer has a single responsibility and strict boundaries on what it can and cannot do.



``` New Terraform Stack Hierachy View
┌─────────────────────────────────────────────────────────────┐
│                     CELL                                    │
│   (opinitated composition of Molecules)                     │
├─────────────────────────────────────────────────────────────┤
│                     MOLECULE                                │
│   (opinionated pattern: 2-5 atoms wired with standards)     │
├─────────────────────────────────────────────────────────────┤
│                     ATOM                                    │
│   (single AWS resource + validation)                        │
└─────────────────────────────────────────────────────────────┘
```


``` Terraform Stack Deployment View (provisioning by factory concept)

┌─────────────────────────────────────────────────────────────┐
│                     CELL FACTORY                            │
│   (fan-out: 1 to many deployment of                         |
|    same module (CELLs) → many accounts in parallel)         │
└─────────────────────────────────────────────────────────────┘
```


``` Factory Layers — logical grouping of factories by concern

NETWORK FACTORY LAYER (shared low-level networking)
┌─────────────────────────────────────────────────────────────┐
│  vpc-factory         │ provisions VPC + subnets per account  │
│  tgw-factory         │ transit gateway attachments           │
│  dns-factory         │ Route53 zones + records               │
└─────────────────────────────────────────────────────────────┘

INFRASTRUCTURE FACTORY LAYER (cross-cutting org-wide services)
┌─────────────────────────────────────────────────────────────┐
│  iam-factory         │ IAM roles across all accounts         │
│  acm-factory         │ certificates in us-east-1             │
│  fms-factory         │ WAF / Firewall Manager policies       │
│  guardduty-factory   │ threat detection org-wide             │
│  security-log-factory│ redirect logs to security account     │
│  backup-factory      │ cross-account backup vault copies     │
│  scp-factory         │ service control policies              │
└─────────────────────────────────────────────────────────────┘

PLATFORM FACTORY LAYER (platform-specific shared infra)
┌─────────────────────────────────────────────────────────────┐
│  eks-factory         │ EKS clusters per platform account     │
│  rds-factory         │ shared Aurora clusters                │
│  ecs-factory         │ ECS clusters + ALBs                   │
│  elasticache-factory │ Redis/Memcached clusters              │
└─────────────────────────────────────────────────────────────┘

APPLICATION FACTORY LAYER (service-specific deployments)
┌─────────────────────────────────────────────────────────────┐
│  api-service-factory │ Lambda + API Gateway per service      │
│  frontend-factory    │ CloudFront + S3 static sites          │
│  worker-factory      │ ECS tasks / batch jobs                │
└─────────────────────────────────────────────────────────────┘
```

**Key insight:** Layers are NOT Terraform modules — they are a logical classification that determines which factories run in which order and against which scope (global vs regional).

**Deployment order:**
```
1. Boostraping Factory Layer → setup minimum basic code to execute on 
    - A. multio account by org level when one orgnisation with root account and landing zone considered
    - B. simple one account level when aws organisation not used

2. Network Factory Layer        → foundation (VPC, DNS)
3. Infrastructure Factory Layer → org-wide services (IAM, security, backup)
4. Platform Factory Layer       → shared compute/data (EKS, RDS, ECS clusters)
6. Application Factory Layer    → service workloads (Lambdas, frontends, APIs)
7. Workload specific layer      → when one custom wordload ( can have mix of network,infra, clusters, apps needed)
```

---

### Concrete Examples

**Example 1 — Building blocks for a secure S3 bucket:**

```
ATOM: aws-s3-bucket          (single bucket resource)
ATOM: aws-kms-key            (single KMS key)
ATOM: aws-s3-bucket-policy   (single bucket policy)

MOLECULE: secure-s3          (combines: s3-bucket + kms-key + bucket-policy + lifecycle rules)

CELL: data-lake-storage      (combines: 3× secure-s3 molecules — raw/processed/curated zones)
```

**Example 2 — ECS service stack:**

```
ATOM: aws-ecs-task-definition
ATOM: aws-ecs-service
ATOM: aws-security-group
ATOM: aws-lb-target-group
ATOM: aws-iam-role

MOLECULE: ecs-service-standard  (task-def + service + sg + target-group + execution-role)

CELL: backend-api-stack         (ecs-service-standard + cloudwatch-alarms-molecule + route53-molecule)
```

**Example 3 — Network foundation:**

```
ATOM: aws-vpc
ATOM: aws-subnet
ATOM: aws-nat-gateway
ATOM: aws-route-table

MOLECULE: vpc-standard          (vpc + 3 public subnets + 3 private subnets + NAT + route tables)

CELL: network-foundation        (vpc-standard + vpc-endpoints-molecule + transit-gateway-molecule)
```

**Example 4 — Factory executing a Cell across accounts:**

```
CELL: cross-account-iam-roles   (iam-role-molecule × N roles defined in config)
      ↓
FACTORY: iam-factory            (executes cross-account-iam-roles Cell in 6 accounts in parallel)
      ↓
LAYER: infrastructure-factory-layer  (logical grouping — iam-factory runs alongside scp-factory, guardduty-factory)
```

---

### Atom

**Definition:** The smallest reusable Terraform primitive — a single AWS resource with its minimal configuration.

**Responsibilities:**
- Provision one AWS resource
- Accept input variables
- Validate input contracts
- Expose outputs

**Must NOT:**
- Make architectural decisions
- Apply environment logic or business rules
- Apply naming conventions (that's `tf-label`'s job via context)
- Orchestrate other modules

**Examples:** IAM Role, S3 Bucket, KMS Key, DynamoDB Table, Security Group, ECS Cluster

**Naming convention:** `tf-atom-<resource>-aws`

```hcl
# Example: iac-terraforms/atoms/aws-iam-role
module "app_role" {
  source = "../../../iac-terraforms/atoms/aws-iam-role"

  role_name              = module.this.id
  assume_role_statements = [...]
  tags                   = module.this.tags
}
```

| Property           | Value |
|--------------------|-------|
| Reusable           | Yes   |
| Stateless          | Yes   |
| Opinionated        | No    |
| Environment-aware  | No    |
| Semantic Versioned | Yes   |

---

### Molecule

**Definition:** An opinionated infrastructure pattern composed of multiple atoms, with enterprise standards baked in.

**Responsibilities:**
- Combine 2-5 atoms into a reusable pattern
- Enforce security policies (encryption, logging, monitoring)
- Apply tagging and backup standards
- Add conditional logic for feature variations

**Must NOT:**
- Handle deployment orchestration or account targeting
- Handle pipeline sequencing
- Act as a runtime engine

**Examples:** Standard RDS (atom-rds + atom-kms + atom-sg + atom-subnet-group), Standard ECS Service (atom-task-def + atom-service + atom-tg + atom-sg), Secure S3 Bucket (atom-s3 + atom-kms + lifecycle + replication)

**Naming convention:** `tf-molecule-<pattern>-aws`

```hcl
# A molecule internally calls atoms:
module "rds_postgres" {
  source = "../atoms/aws-rds-instance"
  # ...
}

module "rds_kms" {
  source = "../atoms/aws-kms-key"
  # ...
}

module "rds_sg" {
  source = "../atoms/aws-security-group"
  # ...
}
```

| Property           | Value |
|--------------------|-------|
| Composed of Atoms  | Yes   |
| Opinionated        | Yes   |
| Reusable           | Yes   |
| Semantic Versioned | Yes   |

---

### Cell

**Definition:** An opinionated composition of molecules that represents a complete deployable stack. Also known as a **Stack**.

A Cell IS a Terraform module — it wires multiple molecules together into a coherent infrastructure unit. A Cell does NOT know how or where it will be executed — that is the Factory's job.

**Strict hierarchy rule:** Cell → references only Molecules → references only Atoms. No skipping levels.

**Responsibilities:**
- Compose multiple molecules into a full infrastructure stack
- Define the wiring and data flow between molecules
- Apply opinionated defaults for the composition
- Expose a clean interface (variables + outputs) for the Factory to consume

**Must NOT:**
- Know about accounts, regions, or targeting
- Handle backend configuration or state
- Execute terraform commands
- Contain orchestration logic

**Examples:**
- `network-foundation` — vpc-standard + vpc-endpoints + transit-gateway-attachment
- `backend-api-stack` — ecs-service-standard + cloudwatch-alarms + route53-record
- `data-lake-storage` — 3× secure-s3 (raw/processed/curated) + IAM-access-molecule
- `cross-account-iam-roles` — N× iam-role-molecule driven by config

**Naming convention:** `tf-cell-<stack-purpose>-aws`

```hcl
# Cell: composes molecules — does NOT know about execution
module "api_service" {
  source = "../molecules/ecs-service-standard"
  context = module.this.context
  # ...
}

module "monitoring" {
  source = "../molecules/cloudwatch-alarms"
  context = module.this.context
  service_name = module.api_service.service_name
  # ...
}

module "dns" {
  source = "../molecules/route53-record"
  context = module.this.context
  target  = module.api_service.lb_dns_name
  # ...
}
```

| Property             | Value |
|----------------------|-------|
| Composed of Molecules| Yes   |
| Opinionated          | Yes   |
| Terraform Module     | Yes   |
| Knows about targeting| No    |
| Semantic Versioned   | Yes   |

---

### Factory

**Definition:** The orchestration and execution engine that provisions Cells (stacks) across accounts in parallel. The Factory is responsible for ALL execution logic — it knows **how** to deploy, **where** to deploy, and calls a **Cell** (the "what") as a Terraform module.

A Factory combines three components:
1. A **pipeline workflow** (from `gh-orchestration-templates/`) — the "how to deploy"
2. A **Cell** (Terraform module from `iac-terraforms/cells/`) — the "what to deploy"
3. An **accounts.yml** metadata registry — the "where to deploy"

**Responsibilities:**
- Execute `terraform init / plan / apply`
- Handle backend configuration (S3 key derivation per target)
- Handle account targeting (assume role into each account)
- Handle region targeting
- Fan out the same Cell across N accounts/regions in parallel
- Pass variables from the metadata registry into the Cell
- Implement approval gates and environment protection

**Must NOT:**
- Define infrastructure resources (that's the Cell's job)
- Make architectural decisions about what to compose (that's the Cell's job)
- Duplicate Cell logic across factories

**How it works:**

```
accounts.yml  →  gh-orchestration-templates (fan-out)  →  Cell module (from iac-terraforms/cells/)
   (where)                  (how)                                  (what)
```

**Execution pattern:**

```bash
# The Factory executes this for EACH target derived from accounts.yml:
terraform init \
  -backend-config="bucket=${STATE_BUCKET}" \
  -backend-config="key=${ACCOUNT_ID}-${SCOPE}/workspace/${FACTORY_NAME}/terraform.tfstate" \
  -backend-config="region=${STATE_REGION}"

terraform plan -var-file=target.tfvars    # target vars from accounts.yml
terraform apply -auto-approve             # after gate approval
```

**Pipeline targeting:**

| Factory | Targets | Filter | Cell Used |
|---------|---------|--------|-----------|
| IAM Factory | `*-global-us-east-1` | `scope == global` | `cells/cross-account-iam-roles` |
| VPC Factory | `*-<region>` | `scope == regional` | `cells/network-foundation` |
| Certificate Factory | `*-us-east-1` | `scope == global` | `cells/acm-certs` |
| ECS Factory | `*-<region>` | `scope == regional` | `cells/ecs-platform` |

**Examples:**
- **IAM Factory** — provisions `cross-account-iam-roles` Cell across all accounts (global scope)
- **VPC Factory** — provisions `network-foundation` Cell per account-region
- **ACM Factory** — provisions certificate Cell in us-east-1 per account
- **GuardDuty Factory** — enables security monitoring org-wide
- **EKS Factory** — provisions EKS cluster Cell in platform accounts

| Property              | Value |
|-----------------------|-------|
| Executes Terraform    | Yes   |
| Targets from YAML    | Yes   |
| Fans out in parallel  | Yes   |
| Contains infra code   | No (calls Cell) |
| Orchestration owner   | Yes   |

---

### Factory Layers

**Definition:** A logical classification of factories by their domain concern. Layers determine deployment ordering and dependency relationships between factories — they are NOT Terraform modules.

| Layer | Purpose | Order | Example Factories |
|-------|---------|-------|-------------------|
| **Bootstrapping Factory Layer** | Minimum prerequisites to enable all other factories | 1 | oidc-provider-factory, state-bucket-factory, pipeline-role-factory, execution-role-factory |
| **Network Factory Layer** | Foundation networking | 2 | vpc-factory, tgw-factory, dns-factory |
| **Infrastructure Factory Layer** | Org-wide cross-cutting services | 3 | iam-factory, fms-factory, guardduty-factory, scp-factory, backup-factory |
| **Platform Factory Layer** | Shared compute/data services | 4 | eks-factory, rds-factory, ecs-factory, elasticache-factory |
| **Application Factory Layer** | Service-specific workloads | 6 | api-service-factory, frontend-factory, worker-factory |
| **Workload-specific Layer** | Custom workload requiring a mix of concerns | 7 | custom-workload-factory (may combine network + infra + platform + app) |

**Bootstrapping variants:**
- **A. Multi-account (org level):** Organisation root account + landing zone — provisions OIDC provider, pipeline role, state bucket, then fans out TerraformExecutionRole to all member accounts
- **B. Single-account:** No org — provisions the same prerequisites within one account

**Deployment ordering rule:** Each layer can assume all layers above it are complete:
```
Bootstrapping → Network → Infrastructure → Platform → Application → Workload-specific
```

**Layer scope mapping:**

| Layer | Typical Scope | State Key Pattern |
|-------|---------------|-------------------|
| Bootstrapping | Global | `<account>-global-us-east-1/workspace/bootstrap/` |
| Network | Regional | `<account>-<region>/workspace/network-factory/` |
| Infrastructure | Global | `<account>-global-us-east-1/workspace/<infra-factory>/` |
| Platform | Regional | `<account>-<region>/workspace/<platform-factory>/` |
| Application | Regional | `<account>-<region>/workspace/services/<name>/` |
| Workload-specific | Mixed | `<account>-<region>/workspace/<workload-name>/` |

---

### How tf-label Connects Everything

Every atom, molecule, and cell (stack) **must** use `tf-label` and **must** include a copy of `exports/context.tf` in their module root. This is a hard convention — no exceptions.

**Convention: context.tf requirement**

| Level | Uses tf-label | Has context.tf copy | Exposes `var.context` |
|-------|:---:|:---:|:---:|
| Atom | Yes | Yes | Yes |
| Molecule | Yes | Yes | Yes |
| Cell (Stack) | Yes | Yes | Yes |
| Factory | No (calls Cell) | No | No (injects context via variables) |

**What `exports/context.tf` provides:**
1. A `module "this"` block that instantiates tf-label with all standard inputs
2. The full `variable "context"` definition (typed object with `optional()` fields)
3. All individual label variables (`namespace`, `environment`, `stage`, `name`, `attributes`, `tags`, etc.)

This means every atom/molecule/cell automatically:
- Accepts a `context` input for chaining
- Exposes `module.this.context` as output for downstream modules
- Has consistent naming (`module.this.id`) and tagging (`module.this.tags`)
- Supports all tf-label features (length limits, custom label order, descriptor formats)

**How to add context.tf to a new module:**
```bash
# Copy from the tf-label repo exports/ into your module root:
cp ../tf-label/exports/context.tf ./context.tf
```

**Resulting module structure (any level):**
```
tf-atom-s3-bucket-aws/        # or tf-molecule-*, tf-cell-*
├── context.tf                ← copied from tf-label/exports/context.tf
├── main.tf                   ← resource/module definitions
├── variables.tf              ← module-specific variables (NOT label vars — those are in context.tf)
├── outputs.tf
└── versions.tf
```

**Context propagation pattern:**

```hcl
# context.tf gives you `module.this` — use it in main.tf:
resource "aws_s3_bucket" "this" {
  count  = module.this.enabled ? 1 : 0
  bucket = module.this.id
  tags   = module.this.tags
}

# Pass context downstream to child modules:
module "kms_key" {
  source  = "../atoms/aws-kms-key"
  context = module.this.context   # ← chaining
  name    = "encryption"          # ← override just the name segment
}
```

**What tf-label produces:**

| Output | Example Value |
|--------|---------------|
| `module.this.id` | `psp-prod-platform-ecs-cluster-ai` |
| `module.this.tags` | `{Namespace: "psp", Environment: "prod", Stage: "platform", Name: "psp-prod-platform-ecs-cluster-ai"}` |
| `module.this.context` | Full context object to pass downstream |

**Context chaining through the hierarchy:**

```hcl
# ATOM — uses module.this from its context.tf:
# tf-atom-s3-bucket-aws/main.tf
resource "aws_s3_bucket" "this" {
  bucket = module.this.id        # e.g. "psp-prod-platform-data-raw"
  tags   = module.this.tags
}

# MOLECULE — passes context to child atoms:
# tf-molecule-secure-s3-aws/main.tf
module "bucket" {
  source  = "../atoms/aws-s3-bucket"
  context = module.this.context
  name    = "data"
  attributes = ["raw"]
}

module "kms" {
  source  = "../atoms/aws-kms-key"
  context = module.this.context
  name    = "encryption"
}

# CELL — passes context to child molecules:
# tf-cell-data-lake-aws/main.tf
module "raw_zone" {
  source  = "../molecules/secure-s3"
  context = module.this.context
  name    = "raw"
}

module "processed_zone" {
  source  = "../molecules/secure-s3"
  context = module.this.context
  name    = "processed"
}

# FACTORY — injects context values when calling the Cell:
# business-stream-platforms/ai/data-lake-factory/terraform/main.tf
module "cell" {
  source      = "../../../../iac-terraforms/cells/data-lake"
  namespace   = "psp"
  environment = var.target_environment   # from accounts.yml via pipeline
  stage       = "platform"
  name        = "data-lake"
  tags        = var.target_tags          # from accounts.yml
}
```

**Key tf-label features:**
- `label_order` — controls segment order in the generated ID (default: `namespace-environment-stage-name-attributes`)
- `id_length_limit` — truncates with a hash suffix for services with name limits (e.g. IAM roles at 64 chars)
- `labels_as_tags` — automatically maps label segments into tags
- `delimiter` — configurable separator (default: `-`)
- `enabled` — disable module to produce empty outputs (for conditional resources)

---

### Relationship Diagram

```
                    ┌─────────────────────┐
                    │     tf-label        │ ← Naming & tagging (used by ALL levels)
                    └──────────┬──────────┘
                               │ context flows down
                               ▼
              ┌────────────────────────────────┐
              │            ATOMS               │ ← Single resources (Terraform modules)
              │  (aws-iam-role, aws-s3, ...)   │
              └────────────────┬───────────────┘
                               │ composed into
                               ▼
              ┌────────────────────────────────┐
              │          MOLECULES             │ ← Opinionated patterns (Terraform modules)
              │  (rds-standard, ecs-service)   │
              └────────────────┬───────────────┘
                               │ composed into
                               ▼
              ┌────────────────────────────────┐
              │         CELLS (STACKS)         │ ← Full compositions (Terraform modules)
              │  (network-foundation, api-svc) │
              │  Does NOT execute — just code  │
              └────────────────┬───────────────┘
                               │ executed by
                               ▼
              ┌────────────────────────────────┐
              │          FACTORY               │ ← Orchestration + Execution
              │  (init → plan → apply)         │
              │  (accounts.yml → fan-out)      │
              └────────────────┬───────────────┘
                               │ classified into
                               ▼
    ┌──────────┬──────────────────┬──────────────┬─────────────┐
    │ Network  │ Infrastructure   │  Platform    │ Application │ ← FACTORY LAYERS
    │  Layer   │     Layer        │    Layer     │    Layer    │   (logical ordering)
    └──────────┴──────────────────┴──────────────┴─────────────┘
              ↑ Bootstrapping Layer runs before all of these
              ↓ Workload-specific Layer runs after (custom mix)
```

**Strict composition rules:**
- Cell references ONLY Molecules (never atoms directly)
- Molecule references ONLY Atoms
- Factory references ONLY Cells (the module to execute)
- All of Atom, Molecule, Cell are Terraform modules
- Only Factory handles execution (init/plan/apply)

---

### S3 State Layout

All Terraform state is centralised in a single S3 bucket with deterministic key paths. Each key represents one Factory execution against one target:

```
all-states-bucket/
├── <account_id>-global-us-east-1/workspace/
│   ├── bootstrap/terraform.tfstate          ← Bootstrapping Layer: OIDC, pipeline role, state bucket
│   ├── iam-factory/terraform.tfstate        ← Infra Layer: global IAM roles
│   ├── acm-factory/terraform.tfstate        ← Infra Layer: CloudFront certs
│   └── fms-factory/terraform.tfstate        ← Infra Layer: Firewall Manager
├── <account_id>-<region>/workspace/
│   ├── network-factory/terraform.tfstate    ← Network Layer: VPC, subnets
│   ├── ecs-factory/terraform.tfstate        ← Platform Layer: ECS cluster, ALB
│   └── services/<name>/terraform.tfstate    ← Application Layer: per-service
└── ORG-prod-global-us-east-1/
    ├── org-foundation/terraform.tfstate     ← Org: SCPs, GuardDuty
    └── cross-account-iams/terraform.tfstate ← Org: pipeline roles
```

**Key design decisions:**
- S3 key = one Factory execution against one target (NOT Terraform CLI workspaces)
- Each key = independent `terraform plan` = safe parallelism
- Scope separation: `global-us-east-1` for IAM/CloudFront/ACM vs `<region>` for regional workloads
- S3 native locking (Terraform 1.10+) — no DynamoDB needed
- Key path includes the factory name → easy to trace back from state to owning factory

---

## Section B: GitHub Orchestration & Execution Strategies

### Overview

Orchestration is handled by reusable GitHub Actions workflows in `gh-orchestration-templates/`. Business stream platforms reference these templates via `workflow_call` — they never contain orchestration logic themselves.

### Available Templates

| Template | Pattern | Purpose |
|----------|---------|---------|
| **factory-fan-out** | Option-C | YAML-driven parallel fan-out: `accounts.yml → discover → plan → approve → apply` |
| **drift-detection** | Audit | `terraform plan -detailed-exitcode` across targets; creates GitHub issues on drift |
| **state-refresh** | Maintenance | `terraform apply -refresh-only` to sync state without changes |
| **scheduled-tasks** | Cron | Multi-task scheduler: drift, refresh, tag-audit, or custom scripts |
| **platform-bot** | ChatOps | Slash commands (`/plan`, `/apply`, `/drift`, `/lock`, `/status`) in issues/PRs |

---

### Factory Fan-Out (Option-C — Chosen Pattern)

This is the primary execution strategy. A metadata registry (`accounts.yml`) is the single source of truth for all targeting decisions.

**Flow:**
```
accounts.yml → Discover targets → Filter (scope/env) → Parallel Plan → Approve → Parallel Apply
```

**Calling pattern:**
```yaml
jobs:
  deploy:
    uses: ./.github/workflows/factory-fan-out.yml
    with:
      accounts_file: business-stream-platforms/<stream>/<factory>/accounts.yml
      terraform_dir: business-stream-platforms/<stream>/<factory>/terraform
      factory_name: iam-factory
      scope_filter: global           # "global" | "regional" | ""
      environment_filter: prod       # "dev" | "uat" | "prod" | ""
      apply: true
    secrets: inherit
```

**Targeting semantics:**
- Fan-out Plan: max 10 parallel jobs
- Fan-out Apply: max 5 parallel jobs, gated by GitHub environment protection rules
- Filtering by scope (global vs regional) and environment (dev/uat/prod)
- State key derived deterministically: `<account_id>-global-us-east-1/workspace/<factory>/terraform.tfstate`

---

### Approaches Evaluated & Rejected

| Approach | Verdict | Reason |
|----------|---------|--------|
| Bash/yq/jq matrix generation | Rejected | Fragile, hard to test locally, scales poorly |
| JSON matrix file (committed) | Viable for <10 targets | Fails at dynamic filtering |
| Terragrunt `run-all` | Rejected | Good parallelism but adds tool dependency; team chose YAML+GHA for consistency |
| **YAML + GitHub Actions matrix (Option-C)** | **Chosen** | Clean separation, testable, scales to 100+ targets |

---

### Drift Detection

Runs `terraform plan -detailed-exitcode` per target on a schedule. Surfaces manual console changes.

```yaml
on:
  schedule:
    - cron: "0 6 * * 1"  # Every Monday at 06:00 UTC
jobs:
  drift:
    uses: ./.github/workflows/drift-detection.yml
    with:
      accounts_file: business-stream-platforms/<stream>/<factory>/accounts.yml
      terraform_dir: business-stream-platforms/<stream>/<factory>/terraform
      factory_name: iam-factory
      notify_on_drift: true
```

**Outputs:** GitHub Step Summary, uploaded plan artifacts, and optionally a GitHub issue with collapsible drift details.

---

### Platform Bot (ChatOps)

Responds to slash commands in issues/PRs:

| Command | Effect |
|---------|--------|
| `/plan iam-factory` | Triggers terraform plan for all IAM factory targets |
| `/apply iam-factory` | Triggers terraform apply (gated by environment protection) |
| `/drift iam-factory` | Runs drift detection |
| `/lock iam-factory ai-prod` | Locks deployments for a specific account |
| `/status` | Shows pipeline status summary |

**Lock mechanism:** GitHub issue labels (`lock:<factory>:<account>`) — lightweight, auditable, no external state.

---

### Scheduled Tasks

A single reusable workflow that supports multiple task types on cron:

| Task | Description |
|------|-------------|
| `drift-detection` | Plan with detailed exit code |
| `state-refresh` | Refresh-only apply to sync state |
| `tag-audit` | Checks for untagged resources via Resource Groups Tagging API |
| `custom` | Runs any script with AWS credentials and target context injected |

---

### Authentication

All workflows use **GitHub OIDC** — no long-lived AWS credentials stored anywhere.

```
GitHub Actions  →  OIDC token  →  STS AssumeRoleWithWebIdentity  →  Pipeline Role (org account)
                                                                          ↓
                                                              AssumeRole → Target Account Role
```

---

## Section C: Business Stream Platforms

### What Is a Business Stream Platform?

A business stream is a team or domain that builds and delivers products to the world. Each business stream gets its own **platform** — a self-contained deployment scope that wires together:
- A **pipeline workflow** from `gh-orchestration-templates/` (how to execute)
- A **Cell** from `iac-terraforms/cells/` (what to deploy)
- An **accounts.yml** metadata registry (where to deploy)

The business stream platform is how a team consumes Sections A (Terraform conventions) and B (orchestration) to deliver their business applications. Each subfolder under `business-stream-platforms/` represents one business stream. Each factory within it provisions a specific Cell across that stream's accounts.

### Structure

```
business-stream-platforms/
└── <stream-name>/
    └── <factory-name>/
        ├── .github/workflows/<factory>.yml   ← Calls reusable workflow template
        ├── accounts.yml                      ← Target registry (single source of truth)
        └── terraform/                        ← Factory's terraform root (calls a Cell module)
            ├── main.tf                       ← module "cell" { source = "../../iac-terraforms/cells/<cell>" }
            ├── variables.tf
            ├── providers.tf
            └── versions.tf
```

### Sample Business Stream

| Component | Description |
|-----------|-------------|
| `aws-iam-factory` | Creates IAM roles across AI dev/uat/prod accounts |
| `aws-org-foundation/bootstrap` | GitHub OIDC provider, pipeline role, centralised state bucket |
| `aws-org-foundation/cross-account-iams-C` | TerraformExecutionRole deployed to all member accounts |

### accounts.yml — The Metadata Registry

This file is the single source of truth for all orchestration targeting:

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
    owner_email: "platform@company.com"
    criticality: "low"
    data_classification: "internal"

  - account_id: "333333333333"
    name: "ai-prod"
    project: "platform-ai"
    department: "AI"
    environment: "prod"
    region: "eu-west-1"
    criticality: "high"
    data_classification: "confidential"
```

Pipelines query this to build the execution matrix — filtering by `environment`, `department`, `region`, etc.

### Multi-Account Model

Each AWS account = one environment. The deployment matrix is:

```
┌───────────────────────────────┬──────────┬──────────┬──────────┐
│ Target                        │ Dev      │ UAT      │ Prod     │
├───────────────────────────────┼──────────┼──────────┼──────────┤
│ AI (Account A) eu-west-1     │ A-eu-dev │ A-eu-uat │ A-eu-prod│
│ AI (Account A) us-east-1     │ A-us-dev │ A-us-uat │ A-us-prod│
│ Accounting (B) eu-west-1     │ B-eu-dev │ B-eu-uat │ B-eu-prod│
├───────────────────────────────┼──────────┼──────────┼──────────┤
│ Org Account (global)         │ ORG-prod (IAM, SCP, Logging)   │
└───────────────────────────────┴──────────┴──────────┴──────────┘
```

---

## Section D: .skills

### Purpose

The `.skills/` directory stores two types of content:

1. **AI agent skill files** — structured documents that teach AI coding assistants (Copilot, Claude) the conventions, patterns, and decisions specific to this architecture. When an agent encounters a relevant task, it reads the skill file for domain-specific guidance.

2. **Conversation logs** — archived sessions that capture architectural decisions, trade-off analysis, and the reasoning behind the chosen patterns. These serve as decision records.

### Current Files

| File | Purpose |
|------|---------|

| `conversations.md` | Step-by-step session log capturing the architecture evolution |

### How Skills Are Used

When you ask an AI agent to work within this architecture (e.g. "create a new factory" or "add an atom module"), the agent reads the relevant skill file to understand:
- Naming conventions
- File structure expectations
- Which patterns were chosen vs rejected
- How components relate to each other

### Adding New Skills

Place new `.md` files in `.skills/` when:
- A significant architectural decision is made (document the alternatives and reasoning)
- A new pattern is introduced that the AI agent should follow
- A common mistake or gotcha is discovered that should be remembered

---

## Folder Structure Summary

```
architecture/
├── README.md                          ← This file
├── .skills/                           ← AI agent skills + conversation logs
│   └── conversations.md
├── gh-orchestration-templates/        ← Reusable GitHub Actions workflows
│   ├── factory-fan-out/               ← Primary: parallel plan/apply across accounts
│   ├── drift-detection/               ← Scheduled drift detection
│   ├── state-refresh/                 ← State sync without changes
│   ├── scheduled-tasks/               ← Cron-based maintenance
│   └── platform-bot/                  ← ChatOps slash commands
├── iac-terraforms/                    ← Module library (atoms → molecules → cells)
│   ├── atoms/                         ← Single resources
│   │   ├── aws-iam-role/
│   │   ├── aws-s3-bucket/
│   │   └── aws-security-group/
│   ├── molecules/                     ← Opinionated patterns (composed of atoms)
│   │   ├── rds-standard/
│   │   ├── ecs-service-standard/
│   │   └── secure-s3/
│   └── cells/                         ← Deployable stacks (composed of molecules)
│       ├── network-foundation/
│       ├── cross-account-iam-roles/
│       └── backend-api-stack/
└── business-stream-platforms/          ← Business streams (each stream owns its factories)
    └── sample-stream/
        ├── aws-iam-factory/           ← Factory: references cells/cross-account-iam-roles
        └── aws-org-foundation/
```
