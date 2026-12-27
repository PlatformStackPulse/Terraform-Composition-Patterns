# How to practically build a scalable Terraform composition

December 2026 · Harry Sarshogh

**In short**

- **Three kinds of module.** An atom is one AWS resource. A molecule joins atoms for one purpose. A cell joins molecules into one unit that Terraform can deploy.
- **One factory runs the cell.** A team writes a few lines of YAML. The pipeline plans every account in parallel, and applies only the plan that a person approved.
- **One state for each deployment.** Platform state lives in one bucket in a dedicated security account.
- **Every module is pinned to a release tag**, so a run never picks up new code by surprise.
- **The rules are short.** My test for each one: can a new engineer understand it in 10 minutes? An AI agent can follow the same rules, with the four skill files at the end.

The first AWS account is not the real test of a Terraform architecture. The tenth account is.

The second test comes when another team has to use your code, and you are not there to explain every variable, every dependency and every deployment step.

Terraform code can work perfectly for the person who wrote it and still be hard to run as a shared platform. The question is not only whether Terraform can create the resources. It is whether the next engineer can understand the design, judge a change and deploy it safely.

This article shows one way to get there. It uses a real, open source example: a factory that turns a few lines of YAML into IAM roles across many AWS accounts.

## Contents

- [Start with the result](#start-with-the-result)
- [Why I wrote this](#why-i-wrote-this)
- [Four pillars](#four-pillars)
- [The words I use](#the-words-i-use)
- [One context for names and tags](#one-context-for-names-and-tags)
- [Atoms: one resource, no opinions](#atoms-one-resource-no-opinions)
- [Molecules: where the decisions live](#molecules-where-the-decisions-live)
- [The cell: one deployable unit](#the-cell-one-deployable-unit)
- [The factory: from request to apply](#the-factory-from-request-to-apply)
- [Four deployment patterns](#four-deployment-patterns)
- [Where the state lives](#where-the-state-lives)
- [Self-service, ownership and audit evidence](#self-service-ownership-and-audit-evidence)
- [Terraform ADRs: the decisions every team must make](#terraform-adrs-the-decisions-every-team-must-make)
- [What production taught me](#what-production-taught-me)
- [Simple rules also work for AI agents](#simple-rules-also-work-for-ai-agents)
- [Trade-offs](#trade-offs)
- [Summary](#summary)
- [The code](#the-code)
- [Sources](#sources)

## Start with the result

A delivery team wants an IAM role that their GitHub release workflow can assume. The role may read release files from one S3 bucket, and nothing else. This is their whole request:

```yaml
# factory-iam-aws/inputs/federated-github.yml
owner: delivery
federated_roles:
  release-reader:
    oidc:
      issuer: token.actions.githubusercontent.com
      audience: sts.amazonaws.com
      subjects: ["repo:example-org/releases:ref:refs/heads/main"]
    grants:
      - actions: [s3:GetObject]
        resources: ["arn:aws:s3:::example-release-manifests/published/*"]
```

The team writes no trust policy, no permissions policy and no Terraform. From these ten lines, the platform:

- creates the role, its policy and the attachment between them;
- writes a trust policy that accepts only that repository and that branch;
- gives the role a standard name and an owner tag;
- shows a reviewer the exact plan, and applies only that plan;
- keeps the state of this request apart from every other request.

To give the same role to a second account, the team adds one name to a list. The rest of this article explains what makes that possible.

## Why I wrote this

I have seen many platforms in my career: how they were built, their technical debt and their limits. They led me to one conclusion. An architect has two main jobs. The first is to make things simple enough that the whole team understands them. The second is to make everyone smarter, by asking questions and sharing ideas. Gregor Hohpe makes a similar point in *The Software Architect Elevator*.

Hohpe also writes about [economies of speed](https://architectelevator.com/ref/economies-of-speed/): today, companies are rewarded for moving fast, not only for being big. For infrastructure, I would put it this way:

**Economy of speed is based on economy of scale.**

You build one standard unit well, and then you repeat it many times at almost no extra cost. A good standard also removes decisions that teams would otherwise make again and again. A team moves fast when the tenth account costs almost the same effort as the first.

Many articles explain how to compose Terraform modules. In the ones I reviewed, I found very little about five things:

- A pipeline that runs `terraform plan` on many accounts and environments at the same time.
- Modules that do not make the consumer solve a jigsaw puzzle.
- Self-service for teams that never write Terraform, with a clear record of who deployed what.
- Where the state should live when one pipeline deploys to many accounts.
- The architecture decisions that every Terraform team must make. I call them Terraform ADRs.

This article covers all five. The patterns come from code I run in production. The modules and the factory are open source in my GitHub organisation, [PlatformStackPulse](https://github.com/PlatformStackPulse).

It is an opinionated approach, for platform engineers and architects who already know Terraform resources, modules, plans and applies. It does not say that every project needs more layers. I use one test for every design choice: **can a new engineer understand it in 10 minutes?**

## Four pillars

A scalable Terraform composition stands on four pillars. One weak pillar limits the other three.

![A scalable Terraform composition stands on four pillars: CI/CD tool, composition, cloud provider and state](images/four-pillars.png)

**1. The CI/CD tool.** The tool decides how much you get for free. If it has no parallel jobs, no reusable pipelines or no approval gates, the platform team must build them in Bash or Python. That works, but the team then owns that code.

**2. The composition.** How do you nest modules, and what are the rules? One convention lets the structure grow without growing the cognitive load. Keep the complexity out of the smallest modules, and manage it in the opinionated modules above them.

**3. The cloud provider.** In this article, that is AWS. The provider sets limits that shape your structure. Some resources are regional and some are global. Some actions need two accounts: when you share a resource with AWS RAM, for example, the consumer account often has to accept the share.

**4. The state.** Do you keep it in one central place, or distribute it? And how does the pipeline move from one state to the next? If the state is organised by group, account and region, the pipeline must walk through it in the same way.

Solving one pillar does not solve the others. Splitting the modules does not split the state. Splitting the state does not set the permissions. Adding parallel jobs does not remove the dependencies between systems.

A composition that stands on these pillars should meet three goals. I check every design against them.

1. **The pipeline runs in parallel.** An engineer can ask “what does my change do in all 10 dev accounts?” or “where has the real infrastructure drifted from the code?” and get the answer in one run.
2. **Cognitive load is low.** Each module says clearly what is exposed and what is hidden. Nobody scratches their head to find the right value to pass.
3. **Teams serve themselves and own the result.** A team adds a small YAML file, runs the pipeline and gets its resources. The pipeline records who deployed what, where and when.

## The words I use

Three building blocks are Terraform code: the atom, the molecule and the cell. The fourth, the factory, runs that code.

| Word | What it is | Naming |
|---|---|---|
| Atom | A module with one AWS resource and strong input validation. It has no opinion about what the resource is for. | `tf-atom-<resource>-aws` |
| Molecule | A module that wires atoms together for one purpose, with company standards built in. | `tf-molecule-<purpose>-aws` |
| Cell | Molecules composed for one need. It is the root that Terraform runs, and one deployable unit. | The `terraform/` folder of its factory |
| Factory | One repository with the inputs, the cell and the pipeline. It runs the cell for many targets. | `factory-<purpose>-aws` |

Five more words describe how a factory runs:

- **Input.** One YAML file with one team’s request.
- **Target.** One account plus one region, such as `111111111111-eu-west-1`. Global services such as IAM and Route 53 use `111111111111-global`, so they are not created again in every region.
- **Deployment.** One input in one target. Each deployment has its own state.
- **Workspace.** The Terraform workspace named after the target. It only selects a state file. It is not a security boundary.
- **Layer.** A logical group of factories, such as network. It only sets the run order. It is not a kind of module.

Some teams call a cell a *stack*. I use only *cell*, because HashiCorp’s *Terraform Stacks* is a different feature.

This is how the pieces fit together in the example. Read it from the inside out: atoms sit inside molecules, molecules sit inside the cell, and the factory runs the cell for each input in each target.

![One cell calls three molecules built from atoms, and the factory runs it for every target and input](images/example-composition.png)

The composition rules are short:

1. Dependencies point down only: cell, then molecule, then atom.
2. An atom is one resource. It makes no decisions about its use.
3. A molecule calls atoms only, and makes the decisions. One molecule has one purpose. Count purposes, not atoms.
4. A cell composes molecules. It contains no account ID and no state path.
5. Only the factory’s pipeline runs `plan` and `apply` against real accounts.

## One context for names and tags

Every atom, molecule and cell gets its name and its tags from one place: [tf-label](https://github.com/PlatformStackPulse/tf-label), a modern rewrite of Cloud Posse’s `terraform-null-label`.

It builds one ID and one set of tags from a few inputs. Namespace `psp`, environment `dev`, name `federated-github` and attribute `release-reader` become `psp-dev-federated-github-release-reader`.

![The label context is set once and flows down from pipeline to cell, molecule and atom](images/label-context.png)

The cell builds the context once. The environment and the input name come from the pipeline, and the owner comes from the YAML file.

```hcl
# factory-iam-aws/terraform/locals.tf (part)
context = {
  namespace   = "psp"
  environment = var.environment
  name        = var.instance        # the name of the input file
  tags        = { Owner = local.intent.owner, Factory = "factory-iam-aws" }
}
```

From there, the wiring is the same everywhere:

- Every module has the same `context.tf`, copied from tf-label. This file is identical in every atom and molecule used in this article.
- A parent passes its context to each child, and can change one part for one child.
- Inside a module, the name is `module.this.id` and the tags are `module.this.tags`.
- The context carries an `enabled` flag. Set it to `false`, and the module creates nothing.

Nobody invents a name by hand, and every resource that supports tags shows its owner and its factory.

## Atoms: one resource, no opinions

An atom is one AWS resource in its own repository. It accepts inputs, validates them and returns outputs. To be exact, it has very little opinion, not zero: its name rule and its validation are already decisions. But it never decides what the resource is for.

This is the whole resource file of the role atom:

```hcl
# tf-atom-iam-role-aws/main.tf
resource "aws_iam_role" "this" {
  count = module.this.enabled ? 1 : 0

  name                  = module.this.id
  description           = coalesce(var.description, "IAM role: ${module.this.id}")
  assume_role_policy    = var.assume_role_policy
  path                  = var.path
  max_session_duration  = var.max_session_duration
  force_detach_policies = var.force_detach_policies

  tags = local.tags
}
```

A thin wrapper must earn its cost. Repeating the provider’s arguments under new names does not. Validation, safe outputs and tests do.

### The rules of an atom

1. **One resource**, always named `this`.
2. **It can be switched off.** A disabled atom creates nothing.
3. **Name and tags come from the context.** They are not separate inputs.
4. **Outputs never fail.** `try(aws_iam_role.this[0].arn, null)` returns `null` when the atom is disabled.
5. **No data sources and no `depends_on`.** Everything the atom needs comes in as an input.
6. **Inputs are validated.** The role atom checks that the trust policy is valid JSON and that the session lasts between 1 and 12 hours. A wrong value fails at plan time with a clear message.
7. **Some variable names are reserved.** `context.tf` already declares names such as `namespace`, `name`, `attributes` and `tags`. An atom must pick other names for its own inputs.

### Testing without an AWS account

Each atom has unit tests that use Terraform’s own test framework with a mock provider. They run in seconds and need no credentials.

```hcl
# tf-atom-iam-role-aws/tests/unit/main_test.tftest.hcl (part)
mock_provider "aws" {}

run "creates_when_enabled" {
  command = plan

  assert {
    condition     = output.role_name == "eg-test-thing"
    error_message = "role_name should equal the tf-label id 'eg-test-thing'"
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables { enabled = false }

  assert {
    condition     = output.role_arn == null
    error_message = "role_arn must be null when the module is disabled"
  }
}
```

Every pull request runs the same checks: format, validate, TFLint, the tests, a Trivy security scan and a documentation check.

Mock tests have a limit. They do not call AWS, so they cannot prove that real permissions work. That needs a test in a sandbox account.

## Molecules: where the decisions live

A molecule wires atoms together for one purpose, and makes the decisions that the consumer should not have to make.

### A mix of atoms: the role molecule

`tf-molecule-iam-service-role-aws` combines a role, a managed policy and the attachment between them. For EC2, it also adds an instance profile. The code is shortened here.

```hcl
# tf-molecule-iam-service-role-aws/main.tf (shortened)
module "role" {
  source = "git::https://github.com/PlatformStackPulse/tf-atom-iam-role-aws.git?ref=v1.1.0"

  context            = module.this.context
  assume_role_policy = local.trust_policy          # built by the molecule
}

module "policy" {
  source = "git::https://github.com/PlatformStackPulse/tf-atom-iam-policy-aws.git?ref=v1.1.0"

  context = module.this.context
  policy  = local.permissions_policy               # built by the molecule
}

module "attachment" {
  source = "git::https://github.com/PlatformStackPulse/tf-atom-iam-role-policy-attachment-aws.git?ref=v1.1.0"

  context    = module.this.context
  role_name  = module.role.role_name               # output of one atom
  policy_arn = module.policy.policy_arn            # output of another atom
}

module "instance_profile" {
  source = "git::https://github.com/PlatformStackPulse/tf-atom-iam-instance-profile-aws.git?ref=v1.1.0"
  count  = local.with_instance_profile ? 1 : 0     # only for EC2

  context   = module.this.context
  role_name = module.role.role_name
}
```

The context goes to every atom, so the role and its policy share one name and one set of tags. The outputs of one atom become the inputs of another, so the consumer never handles an ARN.

### The molecule writes the policies

The consumer describes the role in one typed input. It holds one trust source and a list of grants.

```hcl
# tf-molecule-iam-service-role-aws/definition.tf (part)
variable "definition" {
  type = object({
    service     = optional(string)        # ec2, lambda or ecs-tasks
    oidc        = optional(object({ issuer = string, audience = string, subjects = list(string) }))
    saml        = optional(object({ provider = string, audience = string }))
    principals  = optional(list(string))  # AWS accounts, roles or users
    external_id = optional(string)
    grants      = list(object({ actions = list(string), resources = list(string) }))
  })
}
```

Validation guards this input. Exactly one trust source must be set. OIDC subjects must be exact, with no wildcards. Principals must be account IDs or IAM ARNs.

From the request at the start of this article, the molecule writes this trust statement for the dev account:

```json
{
  "Effect": "Allow",
  "Action": "sts:AssumeRoleWithWebIdentity",
  "Principal": {
    "Federated": "arn:aws:iam::111111111111:oidc-provider/token.actions.githubusercontent.com"
  },
  "Condition": {
    "StringEquals": {
      "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
      "token.actions.githubusercontent.com:sub": ["repo:example-org/releases:ref:refs/heads/main"]
    }
  }
}
```

This is the hardest part of IAM to get right by hand, and the team did not have to write it.

### Many copies of one atom: service-linked roles

A molecule can also repeat one atom. `tf-molecule-iam-service-linked-roles-aws` creates one service-linked role for each AWS service in a map.

```hcl
# tf-molecule-iam-service-linked-roles-aws/variables.tf
variable "roles" {
  description = "Default AWS service-linked roles by catalog key, one per service."
  type        = map(object({ service_name = string }))

  validation {
    condition     = length(distinct([for role in var.roles : role.service_name])) == length(var.roles)
    error_message = "Each AWS service may own only one default service-linked role."
  }
}

# tf-molecule-iam-service-linked-roles-aws/main.tf
module "roles" {
  source   = "git::https://github.com/PlatformStackPulse/tf-atom-iam-service-linked-role-aws.git?ref=v1.1.0"
  for_each = local.enabled ? var.roles : {}

  context      = module.this.context
  attributes   = [each.key]
  service_name = each.value.service_name
}
```

The validation is a rule of AWS, not a rule of mine: an account can have only one default service-linked role for each service. This is the cloud provider pillar at work inside a molecule.

### Exposed and hidden

Every molecule should state its contract in three groups: what you must pass, what you may change, and what is hidden.

![The contract of the role molecule: two groups of inputs are exposed and one group of decisions is hidden](images/molecule-contract.png)

The hidden group is the value of the molecule. If the consumer has to write a trust policy by hand, the molecule has failed. `terraform-docs` writes the inputs into each README, and a CI check fails when they are out of date.

A default is not a guardrail if every caller can change it and nobody notices. So a molecule fixes the values that must not change, and exposes only the rest.

### How a module version is pinned

Every module source in this article has the same shape:

```hcl
source = "git::https://github.com/PlatformStackPulse/<repository>.git?ref=<release tag>"
```

The `ref` at the end is the version. Terraform also has a `version` argument, but it works only for modules from a Terraform registry. With a Git source, `terraform init` stops with an error if you add it.

With a release tag, a reviewer sees at once that a module moves from `v1.1.0` to `v1.2.0`. A tag has one weakness: a person with write access can move it. Protect the tags with a GitHub ruleset, so nobody can change or delete one.

### The rules of a molecule

1. **It calls atoms only.** If you must make an exception, write down the reason.
2. **It passes the context to every atom.**
3. **It pins every atom to a release tag**, such as `v1.1.0`. It never points to a branch.
4. **It validates its own inputs**, on top of what the atoms check.
5. **It is secure by default.** My static-site molecule always blocks public access to the bucket. My CloudFront molecule always redirects to HTTPS.
6. **It stays safe when disabled.** A disabled atom returns `null`, so the molecule must not build strings from those outputs without a guard.
7. **No atom without a molecule.** If no molecule uses an atom, nobody needs that atom yet.

## The cell: one deployable unit

A cell composes molecules for one need. In `factory-iam-aws`, it is the `terraform/` folder, and this is its whole `main.tf`:

```hcl
# factory-iam-aws/terraform/main.tf
module "role" {
  source   = "git::https://github.com/PlatformStackPulse/tf-molecule-iam-service-role-aws.git?ref=v1.2.1"
  for_each = { for key, role in local.roles : key => role if try(role.enabled, true) }

  context               = local.context
  attributes            = [each.key]
  definition            = each.value
  federation_account_id = var.account_id
}

module "group" {
  source   = "git::https://github.com/PlatformStackPulse/tf-molecule-iam-group-membership-aws.git?ref=v1.1.1"
  for_each = { for key, group in try(local.intent.groups, {}) : key => group if try(group.enabled, true) }

  context     = local.context
  attributes  = [each.key]
  user_names  = each.value.users
  policy_arns = try(each.value.policy_arns, [])
}

module "service_linked" {
  source = "git::https://github.com/PlatformStackPulse/tf-molecule-iam-service-linked-roles-aws.git?ref=v1.0.2"
  count  = length(local.linked_roles) > 0 ? 1 : 0

  context = local.context
  roles   = local.linked_roles
}
```

The cell reads the YAML file and sorts its entries. It supports four kinds of role, and groups:

| YAML section | Who assumes the role | Molecule |
|---|---|---|
| `service_roles` | Lambda, EC2 or ECS tasks | Service role |
| `federated_roles` | A workload with an OIDC token, or a user with a SAML assertion | Service role |
| `cross_account_roles` | Named AWS accounts, roles or users | Service role |
| `service_linked_roles` | The AWS service itself | Service-linked roles |
| `groups` | Not a role: existing IAM users join a group | Group membership |

Four points matter here:

- **Three sections share one molecule.** They all need a role, a policy and an attachment. Only the trust is different, and the molecule handles that.
- **The YAML switches features on and off.** A missing section creates nothing. Every entry is on by default, and `enabled: false` removes one entry.
- **The YAML key is the Terraform key.** `release-reader` becomes `module.role["release-reader"]` and the last part of the role name. Removing one role does not move the others.
- **The cell does not know where it runs.** The pipeline passes the account, the environment and the input name as variables.

The cell has its own tests. They load a YAML file with a mock provider and check which molecules are created.

```hcl
# factory-iam-aws/terraform/tests/cell.tftest.hcl (part)
run "skip_disabled_yaml_entries" {
  command = plan
  variables { input_file = "tests/fixtures/flags.yml" }

  assert {
    condition     = length(module.role) == 0 && length(module.service_linked) == 0 && toset(keys(output.group_arns)) == toset(["readers"])
    error_message = "Disabled entries must create no module instance, while enabled siblings retain their keys."
  }
}
```

### Where a cell lives

A cell starts as the Terraform root of its factory. One repository then holds the request, the cell and the pipeline, and you can trace a request from YAML to state. Move a cell into its own repository only when a second factory needs the same composition.

### A bigger cell follows the same rules

I also run a serverless product in production from one cell. It has 87 module calls to about 28 different molecules, and no raw resource in its main file. A CI check fails the build if someone adds one. One route molecule serves about a hundred API routes through `for_each`.

The rule “a cell calls molecules only” has exceptions in real life. In that cell, 4 of the 87 calls go straight to an atom, because a molecule around one atom would add nothing.

## The factory: from request to apply

The **factory** is what deploys the cell. It is one repository that joins three things: the requests (what), a list of accounts (where) and a pipeline (how).

```text
factory-iam-aws/
├── inputs/                  # one YAML file per request
├── accounts.yml             # the accounts, and where the state lives
├── schemas/                 # the allowed shape of the YAML files
├── terraform/               # the cell
├── scripts/
│   ├── discover.py          # checks the YAML and lists the work
│   ├── plan.sh              # plans one deployment and saves the plan
│   └── summarize.py         # builds the review summary
└── .github/workflows/factory-iam-aws.yml
```

I prefer YAML for everything the pipeline needs to know. It is easy to read, and a change shows clearly in the Git history.

```yaml
# factory-iam-aws/accounts.yml (shortened)
state:
  bucket: example-platformstack-iam-state   # in the central account
  region: eu-west-1
  group: member-accounts
accounts:
  - id: "111111111111"
    environment: dev
    home_region: eu-west-1
    inputs: [telemetry, federated-github, delegated-audit]   # and six more
  - id: "222222222222"
    environment: staging
    home_region: us-east-1
    inputs: [telemetry]
```

To give the staging account a new role, you add one name to its `inputs` list. The full sample file gives ten deployments: nine in the dev account and one in the staging account.

No account is written in the Terraform code. The pipeline passes the account in, and the provider refuses to run anywhere else.

```hcl
# factory-iam-aws/terraform/providers.tf
terraform {
  required_version = "= 1.11.3"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }
  backend "s3" {}                            # empty: the pipeline fills it in
}

provider "aws" {
  region              = var.home_region
  allowed_account_ids = [var.account_id]     # stop if this is another account
}
```

The Terraform and provider versions are exact, so every run uses the same tools.

Some resources need two accounts in one run, such as an AWS RAM share that the consumer account has to accept. The cell then configures two providers, one for each side.

### How a factory run works

![One factory run in six steps: discover, plan every target, save each plan, review, approve, then apply](images/factory-run.png)

1. **Discover.** A script checks every YAML file against a schema. It also checks rules that cross files, such as two inputs that would create the same role name. Then it lists the deployments. The person who starts the run can filter by environment, account or input.
2. **Plan every target.** One job runs for each deployment, four at a time. Each job signs in to its account with a short-lived token, confirms that it is in the right account, selects the state and runs `terraform plan`.
3. **Save each plan.** A plan with changes goes to a private S3 bucket, together with a readable copy. The job also writes a small *receipt* with the SHA-256 checksum of both files.
4. **Review.** One summary shows every deployment as changed, unchanged or failed.
5. **Approve.** Each apply job waits in a GitHub environment for its account. A person with the right to approve that account lets it continue.
6. **Apply the saved plan.** The job downloads the plan, checks its checksum and applies exactly that file. Unchanged deployments are skipped.

The parallel part is a GitHub Actions matrix. The discover job writes the list, and the plan job runs once for each entry.

```yaml
# factory-iam-aws/.github/workflows/factory-iam-aws.yml (part)
plan:
  needs: discover
  strategy:
    fail-fast: false                  # one failed plan does not stop the others
    max-parallel: 4
    matrix: ${{ fromJSON(needs.discover.outputs.matrix) }}
  name: Plan ${{ matrix.workspace }} / ${{ matrix.instance }}
  environment: iam-plan-${{ matrix.account }}
```

The apply step is short. The checksum line is the important one.

```sh
# factory-iam-aws/.github/workflows/factory-iam-aws.yml (apply step)
plan="$RUNNER_TEMP/iam.tfplan"
aws s3 cp "$PREFIX/iam.tfplan" "$plan" --region "$STATE_REGION" --only-show-errors
echo "$DIGEST  $plan" | sha256sum --check --status     # stop if the file changed
terraform -chdir=terraform apply -input=false -lock-timeout=5m "$plan"
```

The reviewer approved one exact file, and the checksum proves that the same file is applied. A new plan needs a new review.

### Small details that keep a run safe

- **Plan and apply use different GitHub environments.** Each one holds its own role, so the plan role can be read-only. Each one can also have its own approvers.
- **The account is checked twice**, first by the pipeline and then by the provider.
- **A failed plan blocks every apply.** A missing receipt counts as a failure, never as “no change”.
- **A newer run never cancels an apply.** Two applies for the same deployment wait for each other.
- **The plan text stays out of the log.** An IAM plan shows who can do what. The summary shows only its private location and its checksum.
- **A pull request needs no AWS access.** It runs the YAML checks, `terraform validate`, a security scan and the tests. Real plans run only from the default branch.

## Four deployment patterns

One pipeline shape cannot serve every case. I use four patterns.

| Pattern | Cells | Targets | Use it when |
|---|---|---|---|
| 1. Standalone | One | One per run | One team owns the result, and nothing depends on its outputs. |
| 2. Parallel fan-out | One | Many, at the same time | You want to see one change across many targets quickly. |
| 3. Sequential fan-out | One | Many, one after another | You roll a change out step by step: dev, staging, prod. |
| 4. Workflow | Many | One or many | Cells depend on each other: network first, then cluster, then load balancers. |

Three questions give the answer.

![Three questions lead to the right deployment pattern](images/pattern-choice.png)

### Pattern 1: standalone

One input, one target, one state.

![Standalone pattern: one input, one factory run, one target](images/pattern-1-standalone.png)

In `factory-iam-aws`, this is a run with two filters: account `111111111111` and input `federated-github`. It suits self-service. A team changes its own YAML file and deploys only that file, so one team’s mistake does not block another team.

### Pattern 2: parallel fan-out

The same cell runs against many targets at the same time.

![Parallel fan-out: one cell planned in many accounts at the same time, with one summary](images/pattern-2-parallel-fan-out.png)

This is where speed comes from. You change one molecule version in the cell, start one run, and see the plan for every account side by side.

There are two ways to build it, and I have used both. The first is **in the CI tool**, as in the matrix above. Every job has its own runner, its own sign-in and its own log. The second is **inside one job**: a script runs the plans in parallel on one runner. This works in any CI tool, and `terraform init` runs only once.

```sh
# The second way, as a sketch. targets.txt holds one target per line.
mkdir -p plans

plan_target() {
  local target="$1"                 # for example 111111111111-eu-west-1
  local code=0

  TF_WORKSPACE="$target" terraform plan -detailed-exitcode \
    -out="plans/${target}.tfplan" > "plans/${target}.log" 2>&1 || code=$?

  case "$code" in
    0) echo "$target" >> plans/no_change.list ;;
    2) echo "$target" >> plans/changed.list ;;
    *) echo "$target" >> plans/failed.list ;;
  esac
}
export -f plan_target

xargs -P 10 -I {} bash -c 'plan_target {}' < targets.txt
```

Be careful with the second way. Separate state files do not make a shared working folder safe. The sketch runs every plan from one folder, so test it well. The safe default is one working folder and one Terraform data folder per target.

Both ways depend on the same details. Each deployment has its own state, so parallel runs do not block each other. The exit code of `terraform plan` separates changed, unchanged and failed. And the number of parallel runs has a limit: four to ten is a good start, because more can hit AWS API rate limits.

Drift detection is the same pattern on a schedule. A refresh-only plan runs on every target, and the owning team receives the plans that show drift. The public sample does not include this job yet.

### Pattern 3: sequential fan-out

The same cell runs against the targets one after another, in an order you choose.

![Sequential fan-out: dev, then staging, then prod, and a failed step stops the run](images/pattern-3-sequential-fan-out.png)

By default, a failed step stops the run, which protects prod when staging fails. For independent targets, such as 10 dev accounts, the run can continue.

`factory-iam-aws` has no fixed order inside one run. For an ordered rollout, I start one run per environment: `dev`, then `staging`, then `prod`. The sample `accounts.yml` has only `dev` and `staging`.

The cell has one pin for each molecule, and all accounts share it. So a new version is one change in the code, and the order of the runs decides which account gets it first. Finish the rollout before you merge the next change, because the next run in `prod` uses everything that is already merged.

The two fan-out patterns combine well. For independent targets, a simple rule covers most cases: **plan in parallel, apply in order.**

### Pattern 4: workflow

A workflow runs different cells in order, because they depend on each other. Each step has its own factory and its own state.

![Workflow pattern: network cell, then cluster cell, then edge cell, each feeding the next](images/pattern-4-workflow.png)

```yaml
# A sketch with example factory names. Each factory workflow must allow workflow_call.
jobs:
  network:                         # VPC and DNS
    uses: PlatformStackPulse/factory-network-aws/.github/workflows/factory-network-aws.yml@main
    with: { environment: dev, apply: true }

  cluster:                         # ECS or Kubernetes cluster
    needs: network
    uses: PlatformStackPulse/factory-ecs-aws/.github/workflows/factory-ecs-aws.yml@main
    with: { environment: dev, apply: true }

  edge:                            # load balancers and API gateway
    needs: cluster
    uses: PlatformStackPulse/factory-edge-aws/.github/workflows/factory-edge-aws.yml@main
    with: { environment: dev, apply: true }
```

A step shares data with the next step through published outputs, for example SSM parameters. Do not plan a later cell against outputs that do not exist yet.

An IAM factory is often the first step of a workflow, because a role must exist before the service that uses it.

## Where the state lives

The rule is **one state per deployment, in a place the pipeline can always find**. For the location, I use a hybrid: platform state is central, and microservice state stays with the service.

![Platform state lives in a central bucket, and microservice state lives in the member account](images/state-location.png)

| State of | Lives in | Why |
|---|---|---|
| The organisation: policies, organisation-wide security | Central bucket, `organization` group | Very few people may change it. |
| The platform in member accounts: network, IAM, clusters | Central bucket, `member-accounts` group | One pipeline deploys to many accounts and needs one place to look. |
| Microservices: ECS services, Lambda functions, API routes | A protected bucket in the member account | The service team owns it, and it can move with the service. |

### One central bucket

Take an AWS organisation with several member accounts. Keep the platform’s Terraform state in one S3 bucket, in a dedicated security account with very few users. This article calls it the central account. Turn on versioning, and replicate the bucket to a second one as a backup.

Many teams use the organisation (management) account for this. It works, but it is the weaker choice. AWS [recommends](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_best-practices_mgmt-acct.html) keeping resources out of the management account, and one reason is that service control policies do not restrict it.

```text
example-platformstack-iam-state/           # one bucket, in the central account
├── organization/                          # state of the organisation itself
│   └── 000000000000-global/
│       └── factory-scp-aws/...            # an example name
├── member-accounts/                       # state of everything in member accounts
│   ├── 111111111111-global/               # IAM, Route 53: once per account
│   │   └── factory-iam-aws/
│   │       ├── federated-github/terraform.tfstate
│   │       ├── delegated-audit/terraform.tfstate
│   │       └── telemetry/terraform.tfstate
│   ├── 111111111111-eu-west-1/            # regional resources, Ireland
│   │   └── factory-network-aws/...        # an example name
│   └── 222222222222-global/
│       └── factory-iam-aws/
│           └── telemetry/terraform.tfstate
└── factory-plans/                         # saved plans, kept for a short time
```

Read any path, and you know the account, the region, the factory and the request. Each level maps to a setting of Terraform’s S3 backend:

| Level | Question it answers | Backend setting | Example |
|---|---|---|---|
| Group | The organisation itself, or its member accounts? | `workspace_key_prefix` | `member-accounts` |
| Target | Which account and region? | The workspace name | `111111111111-global` |
| Factory and input | Which factory, and which request? | `key` | `factory-iam-aws/federated-github/terraform.tfstate` |

### How the pipeline finds the state

The pipeline reads these values from `accounts.yml` and runs three commands.

```sh
# factory-iam-aws/.github/actions/prepare/action.yml (part)

# 1. Connect to the bucket, the group and the key
terraform -chdir=terraform init -input=false -lockfile=readonly \
  -backend-config="bucket=$(field bucket)" \
  -backend-config="region=$(field state_region)" \
  -backend-config="workspace_key_prefix=$(field state_group)" \
  -backend-config="key=factory-iam-aws/$instance/terraform.tfstate" \
  -backend-config=use_lockfile=true -backend-config=encrypt=true

# 2. Select the target
if [[ "$PHASE" == plan ]]; then
  terraform -chdir=terraform workspace select -or-create "$workspace"
else
  terraform -chdir=terraform workspace select "$workspace"
fi

# 3. Make sure the selection worked
[[ "$(terraform -chdir=terraform workspace show)" == "$workspace" ]]
```

- **`init` runs first.** Workspaces live in the backend, so Terraform must connect to the bucket before it can select one.
- **Only a plan may create a workspace.** An apply must find the workspace that its plan used. If it is missing, the apply stops.
- **Nobody types a state path by hand.** The last check also makes sure that a run never falls back to the `default` workspace.

**Is a workspace safe for this?** HashiCorp warns that CLI workspaces are not a strong isolation boundary between environments, and that is correct. Here, a workspace only selects a state file. The isolation comes from the IAM role that the run uses in the target account, and from the access rules on the state bucket.

### A name is part of the path

The name of an input file is part of its state key and part of its role names, so a rename is not a small change. If you rename `federated-github.yml`, Terraform sees a new, empty state and plans new roles, while the old roles stay behind in the old state. Treat four changes as a state migration: the group, the account, the bucket and the input file name.

Retiring an input also has an order:

1. Keep the input in `accounts.yml`.
2. Empty its role and group sections.
3. Review and apply the plan that deletes the resources.
4. Only then remove the file and its entry in `accounts.yml`.

If you delete the file first, no deployment points at the state any more, and the roles stay in AWS with no owner.

### Bringing existing roles into the factory

Most teams already have IAM roles before they have a factory. You do not have to delete and recreate them. Move them one at a time, and send each step through the normal pipeline:

1. **Describe the role in YAML**, as it is today, and run a plan. The plan shows a new role, because the state does not know the old one yet.
2. **Compare the names.** The factory builds the role name from the label. AWS cannot rename a role, so if the names differ, do not import it. Create the new role next to the old one, move its users, and then retire the old one.
3. **Release the role from its old state**, if another Terraform state still manages it. A `removed` block with `destroy = false` does this and leaves the role in AWS. Two states must never manage the same role.
4. **Add an import block to the cell**, for one deployment only.
5. **Read the new plan.** It must show one import and nothing to destroy. Apply it, and then remove the import block.
6. **Clean up the old policies.** The import covers only the role. The factory adds its own policy, but the old ones stay attached, and Terraform does not show them. Detach them when the new policy works.

A service-linked role is a good first case. AWS chooses its name, and it often exists already because a service created it:

```hcl
# factory-iam-aws/terraform/import.tf (temporary)
import {
  for_each = var.account_id == "111111111111" && var.instance == "linked-ecs" ? toset(["ecs"]) : toset([])

  to = module.service_linked[0].module.roles[each.key].aws_iam_service_linked_role.this[0]
  id = "arn:aws:iam::111111111111:role/aws-service-role/ecs.amazonaws.com/AWSServiceRoleForECS"
}
```

The condition matters. All deployments share one cell, so without it every other deployment would try to import the same role.

### When the state belongs in the member account

For microservices, I keep the state in a protected bucket inside the member account. This covers small pieces such as an ECS service, a Lambda function or the routes of an API. There are three reasons:

- **Migration.** A service sometimes moves to another cluster or account. Its state should be able to move with it.
- **Independence.** An engineer can work in their own account and never needs access to the central bucket.
- **Blast radius.** A mistake in one service’s state stays inside that account.

The pipeline does not change. Only the values in the YAML change.

```yaml
state:
  bucket: tfstate-222222222222-eu-west-1   # in the member account
  region: eu-west-1
  group: services
```

### Protecting the state

- **Encrypt and version the bucket.** Versioning is the way back after a bad write. Replication to a second bucket covers the loss of the first one. It can copy a bad write too, so use both.
- **Use S3 native locking** with `use_lockfile`. No DynamoDB table is needed.
- **Give access to pipeline roles only**, and scope each role to its own paths. The plan role reads state and writes plans. The apply role writes state.
- **Delete saved plans after a few days.** A plan file can hold sensitive values. Put a short lifecycle rule on `factory-plans/`, and keep the state itself.
- **Do not read another factory’s state file.** Reading it needs access to the whole file. The owning factory should publish the few values that others need.

Small states do not limit the blast radius if the pipeline role is broad. One wide role connects all the states again.

### Transient environments

A developer sometimes needs a private copy of a cell, next to the dev environment. The code does not change. Only the instance name changes, for example to `pr-482`. It becomes part of every resource name and part of the state key, so the copy is separate. Shared parts, such as the VPC, are read from the dev environment and not created again.

Transient environments need three safety rules: an expiry tag on every resource, a scheduled job that destroys expired copies, and a cost limit per copy.

## Self-service, ownership and audit evidence

Self-service does not mean moving a complex Terraform interface into YAML. The consumer still needs a contract they can understand and a safe way to change it. The design serves three kinds of consumer:

| Consumer | What they write | Example |
|---|---|---|
| YAML user | A YAML file | A delivery team asks for a role for its release workflow |
| Cell composer | HCL that combines molecules | A platform engineer adds a new molecule to a cell |
| Module author | Atoms and molecules | Platform Engineering |

### A second example

The compliance team uses an audit tool that runs in another AWS account. It needs to read exported evidence files from one S3 bucket. This is a cross-account role with an external ID, and it is easy to get wrong by hand. With the factory, a team member adds one file:

```yaml
# factory-iam-aws/inputs/delegated-audit.yml
owner: compliance
cross_account_roles:
  evidence-reader:
    principals: ["arn:aws:iam::333333333333:role/AuditCollector"]
    external_id: example-audit-tenant
    grants:
      - actions: [s3:GetObject]
        resources: ["arn:aws:s3:::example-audit-evidence/dev/exports/*"]
```

Then they add `delegated-audit` to the `inputs` list of the dev account and open a pull request. Eight lines of YAML give a role, a permissions policy, the attachment, and a trust policy that names one caller and checks the external ID.

To remove the role later, they set `enabled: false` on that entry. The next plan shows the deletion, and a person reviews it like any other change.

### Five guardrails

1. **Schema check.** A wrong field fails in seconds, on the pull request, with no AWS access.
2. **Checks across files.** The discover script rejects two roles with the same key in one file, two inputs that would create the same role name, a role name longer than 64 characters, and two inputs that claim the same service-linked role in one account.
3. **Validation in the molecule.** A role must have exactly one trust source, exact OIDC subjects and named AWS principals.
4. **Least-privilege pipeline roles.** The plan role can read IAM. The apply role can do only the IAM operations that the factory needs. This is the strongest guardrail.
5. **One state per input.** A bad file affects only its own roles.

### An IAM factory needs extra care

A person who can merge a YAML file can create a role with permissions. Three protections matter:

- **The factory cannot change its own roles.** The plan and apply roles are created outside the factory, and the apply role has no permission to change them.
- **Every grant is reviewed twice**, in the pull request and again in the saved plan.
- **A fixed upper limit.** In a real organisation, add a permissions boundary or a service control policy, so no role from this factory can go past that limit. The public sample does not include this yet.

### Ownership

| Who | Owns |
|---|---|
| Platform Engineering | Atoms, molecules, the cell and the pipeline |
| The team named as `owner` in a YAML file | The content of that file |
| The approvers of each account | The decision to apply a plan in that account |
| SRE and Cloud Engineering | Organisation guardrails and approval rules |

The `owner` becomes an `Owner` tag on every role, so ownership is visible in AWS too. A tag cannot check that this is the right team. That check stays with the reviewer.

### Evidence for audits such as SOX

Auditors ask who changed what, where and when, and who approved it. The pipeline produces this evidence as a side effect of normal work.

![Every change leaves a trail: pull request, saved plan, approval, apply log and CloudTrail](images/audit-evidence.png)

- The pull request shows the change and its author.
- The saved plan shows exactly what was applied, and its checksum proves that it did not change after the review.
- The apply job waits for an approver of that account.
- The run summary shows every target and input, and its result.
- The role session name is `iam-<run_id>-plan` or `iam-<run_id>-apply`, so CloudTrail links each AWS change to one pipeline run.

Two details need care. A `CODEOWNERS` file only names the reviewers. It becomes a gate when branch protection requires their approval. And if your auditors need the plan text for longer than a few days, copy the readable file to storage that nobody can edit.

This design produces the evidence that auditors ask for. Whether you are compliant is a decision for your own auditors.

## Terraform ADRs: the decisions every team must make

Write down a small set of Terraform decisions before the code grows. I call them Terraform ADRs (architecture decision records). Each one is a short page with five parts: the context, the options, the decision, the consequences, and when to review it.

These are my own answers. Your context may lead to different ones, and that is the reason to write them down.

| Decision | Question | My answer |
|---|---|---|
| 1. Layers | Do we split the design into layers, or keep one cell? | Split when parts change at different speeds, or have different owners or approvers. If not, keep one cell. |
| 2. Pipeline | Do we use a standalone pipeline driven by YAML input? | Yes, as soon as there is more than one target, or the consumer does not write Terraform. |
| 3. Cell location | Does a cell get its own repository? | Only when a second factory needs the same composition. |
| 4. State split | How small is one state? | One factory, one target, one input. Split by blast radius, by how often it changes and by who owns it. |
| 5. State reads | May one layer read another layer’s state file? | No, by default. The upper layer publishes outputs, for example to SSM Parameter Store. |
| 6. State location | One central bucket, one per account, or a hybrid? | Hybrid: platform state is central, and microservice state lives in the member account. |
| 7. Target isolation | How is one target kept apart from another? | One workspace per target selects the state. One IAM role per target limits what a run can touch. |
| 8. Global resources | Where do IAM and DNS go in a multi-region account? | In the target `<account_id>-global`, once per account. |
| 9. Versions | How do modules move from dev to prod? | Pin every atom and molecule to a release tag. Raise the pin once in the cell, then apply it to dev, staging and prod, in that order. |
| 10. Fan-out engine | Does the CI tool fan out, or a script inside one job? | A CI matrix when each deployment needs its own sign-in, log and approval. A script when there are many targets and `init` is slow. |
| 11. Plan integrity | How do we know that the applied plan is the reviewed plan? | Save the plan once, with a checksum. Check it, then apply that file. |
| 12. Drift | How do we find and handle manual changes? | A scheduled refresh-only plan on every target. The owning team accepts the change or reverses it. |
| 13. Ownership | Who owns the pipeline, and who approves production? | Platform Engineering owns the factory. Each YAML file names its owner. The approvers of an account approve its applies. |

Three of these need a longer note.

**Reading other state (5).** Published outputs give the consumer only what it needs, and they let the owner change the inside of a layer without breaking others. They are an interface too, so they need an owner and stable names.

**Where a domain ends (6).** In a hybrid model, the hard question is which state goes where. I ask three things: who is on call for these resources, who approves changes to them, and may they move to another account one day? If a service team answers all three, the state belongs in their account.

**Isolation (7).** A person must never get production access only by typing another account ID. The IAM role and its approval gate must decide that, not the name of a workspace.

## What production taught me

1. **Guard the rules with CI.** A rule that nobody checks will be broken. One line in the pipeline of my serverless product counts raw resources in the cell and fails the build if the count is not zero.
2. **A green check can mean zero tests.** `terraform test -filter` expects a file. Give it a folder, and it prints “Success! 0 passed” and exits without an error. Several of my own modules passed CI that way. Use `-test-directory` for a folder, and make CI check that the number of tests is not zero.
3. **A pin protects you only if it points to the right code.** I have pinned modules to commits that never reached GitHub, and some of my first release tags held only an empty template. Everything looked correct until the first clean `terraform init` and `terraform validate`. Publish in order: atoms, then molecules, then the factory. Run both commands from a clean folder in CI at every level.
4. **Refactor with `moved` blocks.** I changed about a hundred single module calls into `for_each` groups. A `moved` block for each one told Terraform that nothing should be destroyed. Still read the plan: a `moved` block does not make the other changes in the same pull request safe.
5. **One repository per module has a cost.** Terraform clones a Git source once per module instance, not once per repository. My large cell needs about 680 clones for one `init`, and two failed clones once stopped a production deployment. I now run `init` through a retry script and cache the module folder.
6. **Hand-written environment folders drift.** That product has one folder per environment, and each folder repeats the same call to the cell. I needed an extra check to keep the copies equal. A factory with a YAML list of accounts removes this problem.
7. **A cancelled apply leaves a lock.** Every later run fails until someone removes it. No workflow that can reach `terraform apply` may cancel a running job. If a run is interrupted, check the real infrastructure, the state and the lock before you recover. Forcing the lock open while another run is still writing is dangerous.
8. **The lock file pins providers, not modules.** `.terraform.lock.hcl` records provider versions only. Module versions are a separate job.

## Simple rules also work for AI agents

The rules in this article are short, strict and easy to check, so they fit AI coding agents well. I have put them into four skills that anyone can download. They are in the [ai-skills folder](ai-skills) of `Terraform-Composition-Patterns` on GitHub. A skill is a short text file that an agent reads before it starts a task.

| Skill file | What the agent does with it |
|---|---|
| `terraform-atom/SKILL.md` | Writes a new atom: one resource, validated inputs, safe outputs, unit tests |
| `terraform-molecule/SKILL.md` | Wires atoms into a molecule for one purpose |
| `terraform-cell/SKILL.md` | Composes molecules into a cell that reads YAML |
| `terraform-factory/SKILL.md` | Builds the four pipeline jobs (discover, plan, review, apply), and adds, changes or retires a YAML input |

Each skill is a folder with one `SKILL.md` file. For Claude Code, copy the folders into `.claude/skills/` in your project. For another agent, give it the file that fits the task. The skills can be short because the rules are short.

### A short example

A developer asks the agent:

```text
Our Lambda function in the dev account reads messages from the billing-events queue.
Add a role for it to the IAM factory. The owner is the billing team.
```

This is a new request for a factory, so the agent reads `terraform-factory/SKILL.md`. It should write one input file:

```yaml
# factory-iam-aws/inputs/service-billing.yml
owner: billing
service_roles:
  queue-reader:
    service: lambda
    grants:
      - actions: [sqs:ReceiveMessage, sqs:DeleteMessage, sqs:GetQueueAttributes]
        resources: ["arn:aws:sqs:eu-west-1:111111111111:billing-events"]
```

Then it adds `service-billing` to the inputs of the dev account, runs the checks and opens a pull request. It never runs `apply`. A person still has to answer four questions:

- Is this the right queue, and does the function need all three actions?
- Is anything missing? This role cannot write logs, for example, so the agent should ask about it and not add the permission on its own.
- Is `billing` really the team that owns this role?
- Does the saved plan show three new resources (the role, its policy and the attachment) and nothing else?

Generated code goes through the same pull request checks as code written by hand.

This is the 10-minute test again, with a new kind of team member. If a new engineer can follow the design, an agent can follow it too.

## Trade-offs

This design is not free. It pays back when the number of targets and teams grows.

- **More modules.** One role goes through three or four atoms, a molecule and a cell. For one account and one team, this is too much. Start with fewer levels and split when the pain is real.
- **Deeper than HashiCorp recommends.** HashiCorp’s [module composition guide](https://developer.hashicorp.com/terraform/language/modules/develop/composition) recommends a flat module tree with one level of child modules. This design has a fixed depth of three levels, to get the same contract and the same owner at every level.
- **Many small runs.** Ten deployments mean ten plan jobs. The factory accepts up to 256 deployments in one run, which is the limit of a GitHub Actions matrix.
- **The pipeline is a product.** It needs versions, tests and an owner. If the pipeline breaks, every team stops.
- **The central bucket is a high-value target.** Whoever can read it can read every state. Scope the access tightly.
- **State and plans can hold sensitive values**, such as an external ID. `sensitive = true` hides a value on the screen, but it does not keep it out of the state or the plan file.

### Where to start

Start with one request that teams repeat often. An IAM role is a good first case: it has a clear consumer, a small input and a result that you can test. Build one reliable factory, use it for a few independent accounts, and then ask:

- Did teams stop waiting for routine changes?
- Can an engineer judge a cross-account change more easily?
- Can someone other than the first author recover a failed run?

If the answer is no, another layer will not fix it. For a small team with one account, a flatter structure may stay the better choice.

## Summary

The goal is not a beautiful Terraform repository. The goal is a repeatable way for people to make changes with confidence.

1. Atoms, molecules and cells describe **what** to deploy. Dependencies point down only.
2. One label context gives every resource its name and tags.
3. Each molecule states what is exposed and what is hidden.
4. A factory decides **where** and **how**, with four patterns: standalone, parallel fan-out, sequential fan-out and workflow.
5. One state per deployment makes parallel work safe.
6. Self-service with guardrails gives teams ownership and gives auditors evidence.
7. Terraform ADRs record the decisions, so the team can explain them later.

Economy of speed is based on economy of scale. In Terraform, scale means that the next target is a few more lines in a YAML file.

Where does your Terraform setup create the most friction today: module design, pipelines, state boundaries or team ownership?

## The code

- The complete factory, with its cell and its pipeline: [factory-iam-aws](https://github.com/PlatformStackPulse/factory-iam-aws)
- The label module: [tf-label](https://github.com/PlatformStackPulse/tf-label)
- The atoms and molecules: [PlatformStackPulse on GitHub](https://github.com/PlatformStackPulse)

## Sources

- Gregor Hohpe, [Economies of Speed](https://architectelevator.com/ref/economies-of-speed/), and *The Software Architect Elevator* (O’Reilly, 2020)
- HashiCorp, [Module Composition](https://developer.hashicorp.com/terraform/language/modules/develop/composition)
- AWS, [Best practices for the management account](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_best-practices_mgmt-acct.html)
- bard.sh, [Terraform Modules: Composition Over Abstraction](https://bard.sh/posts/terraform-modules-composition-over-abstraction/)
- M. Chittineni, [How do you structure Terraform code for multiple environments and providers?](https://github.com/mchittineni/ultimate-devops-guide/blob/main/infrastructure-as-code/how-do-you-structure-terraform-code-for-multiple-environments-and-providers.md)
