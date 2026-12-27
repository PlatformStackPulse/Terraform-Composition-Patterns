---
name: terraform-factory
description: Build or change a Terraform factory, the repository that runs one cell for many AWS accounts from YAML inputs with a discover, plan, review and apply pipeline. Also use to add, change or retire a YAML input in a factory-<purpose>-aws repository. Not for other things called a factory, such as an AI factory or a software factory.
---

# Terraform factory

A factory is one repository, named `factory-<purpose>-aws`, that joins the requests (what), the accounts (where) and the pipeline (how). It runs one cell for every input in every target.

- **Target**: one account plus one region, such as `111111111111-eu-west-1`, or `111111111111-global` for global services such as IAM.
- **Deployment**: one input in one target. Each deployment has its own state.

```text
factory-<purpose>-aws/
├── inputs/            # one YAML file per request
├── accounts.yml       # the accounts, and where the state lives
├── schemas/           # JSON schemas for both kinds of YAML
├── terraform/         # the cell, see the terraform-cell skill
├── scripts/           # discover, plan, summarize
└── .github/workflows/
```

Choose the task: **A** to work with an input, **B** to build or change the pipeline.

## A. Work with a YAML input

### Add

1. Copy the closest file in `inputs/`. Use a short, lowercase, hyphenated name. It becomes part of the resource names and of the state path.
2. Set `owner` to the team that asked.
3. Ask for exact actions, resources and callers. Do not guess them, and do not use wildcards to make it work.
4. Add the file name, without `.yml`, to `inputs` of each account in `accounts.yml`.
5. Say what the request leaves out. For example, a Lambda role without log permissions cannot write logs. Ask, and do not add permissions on your own.
6. Run the discover script and the tests, then open a pull request. List the accounts, the trust and the permissions in it.

```yaml
# inputs/delegated-audit.yml
owner: compliance
cross_account_roles:
  evidence-reader:
    principals: ["arn:aws:iam::333333333333:role/AuditCollector"]
    external_id: example-audit-tenant
    grants:
      - actions: [s3:GetObject]
        resources: ["arn:aws:s3:::example-audit-evidence/dev/exports/*"]
```

### Change

To remove one entry, set `enabled: false`. Never rename an input file or a key as a small edit: Terraform plans new resources, and a renamed file leaves the old ones behind in the old state.

### Retire

Keep this order:

1. Keep the input in `accounts.yml`.
2. Remove its resource sections, and keep `owner`.
3. Have the plan that deletes the resources reviewed and applied.
4. Only then delete the file and its entries in `accounts.yml`.

If the file goes first, no deployment points at the state any more, and the resources stay in AWS with no owner.

## B. Build or change the pipeline

| Job | What it does | Must hold |
|---|---|---|
| discover | Checks the YAML, filters, prints the list of deployments | Needs no AWS access |
| plan | One job per deployment, in parallel | `fail-fast: false`, four at a time, read-only role |
| review | One summary: changed, unchanged or failed | A missing receipt means failed |
| apply | Applies the saved plan of each changed deployment | Approval per account, checksum first |

### Discover

- Check every YAML file against its schema, and reject duplicate YAML keys.
- Reject problems that cross files: the same resource name twice in one account, a missing input, an input that no account uses, a name that is too long.
- Fail if there are no deployments, or more than 256, the limit of a GitHub Actions matrix.

### Plan

1. Sign in with OIDC and a short-lived token. Never store AWS keys.
2. Compare the account from `aws sts get-caller-identity` with the target.
3. Run `init` with the backend values, then select the workspace, then check it:

```sh
terraform -chdir=terraform init -input=false -lockfile=readonly \
  -backend-config="bucket=$BUCKET" \
  -backend-config="region=$STATE_REGION" \
  -backend-config="workspace_key_prefix=$STATE_GROUP" \
  -backend-config="key=$FACTORY/$INSTANCE/terraform.tfstate" \
  -backend-config=use_lockfile=true -backend-config=encrypt=true

terraform -chdir=terraform workspace select -or-create "$TARGET" # plan only
[[ "$(terraform -chdir=terraform workspace show)" == "$TARGET" ]]
```

4. Run `terraform plan -detailed-exitcode -out=...`. Exit code 0 is unchanged, 2 is changed, and anything else is failed.
5. For a changed plan, save the plan and a readable copy to the private bucket, and write a receipt with the SHA-256 checksum of both.

### Apply

- Run only from the default branch, only when apply was requested, and only if every plan succeeded.
- Use a separate GitHub environment, with its own role and its own approvers, for each account.
- Select the workspace without `-or-create`. If it is missing, stop.
- Check the checksum, then apply that exact file. Never plan again in this job.
- Set `cancel-in-progress: false`, with one concurrency group per deployment.

```sh
echo "$DIGEST  $plan" | sha256sum --check --status # two spaces
terraform -chdir=terraform apply -input=false -lock-timeout=5m "$plan"
```

### Safety rules

1. A pull request runs checks and mock tests only. It gets no AWS access.
2. Never print a plan in the log, and never upload the plan file as a GitHub artifact. It can hold sensitive values.
3. The apply role can do only what this factory needs, and cannot change the factory's own roles.
4. Never read another factory's state file. Read the values it publishes, for example in SSM Parameter Store.
5. Encrypt and version the state bucket, and delete saved plans after a few days.
6. The workspace only selects a state file. The IAM role is the security boundary.
7. Give the plan role read access to the resources and the state, and write access only to the lock, the saved plans and the first empty state of a new target.
8. Keep the state bucket in a dedicated security account, not in the AWS Organizations management account.

### Roll out a change

One run plans every selected target in parallel. To apply in order, start one run per environment: dev, then staging, then prod. Read the result of each run before you ask for the next.

## Check before you finish

- Run the discover script with no filter, and again with a filter for one account and one input.
- Test the cross-file checks, the receipts and a missing receipt.
- Run the cell checks from the `terraform-cell` skill.
- Tell the reviewer which accounts are affected.
- Report what you ran and what you did not run. A green mock test is not proof that the permissions work in AWS.

Never start a run with apply, approve a deployment, force a state lock open or edit state yourself. Ask a person to do it.
