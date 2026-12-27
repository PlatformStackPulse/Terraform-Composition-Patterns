# AI skills for the atom, molecule, cell and factory pattern

Four skills that teach an AI coding agent the rules from [the article](../README.md). Each skill is one folder with a `SKILL.md` file.

| Skill | Use it to |
|---|---|
| [`terraform-atom`](terraform-atom/SKILL.md) | Write a module with one AWS resource |
| [`terraform-molecule`](terraform-molecule/SKILL.md) | Wire atoms into a module with one purpose |
| [`terraform-cell`](terraform-cell/SKILL.md) | Compose molecules into the root module that reads YAML |
| [`terraform-factory`](terraform-factory/SKILL.md) | Build the pipeline, or add, change and retire a YAML input |

Here, a factory is a repository that runs one Terraform cell for many AWS accounts. A complete example is [factory-iam-aws](https://github.com/PlatformStackPulse/factory-iam-aws).

## Install

For Claude Code, copy the folders into `.claude/skills/` in your project, or into `~/.claude/skills/` for all your projects:

```sh
git clone https://github.com/PlatformStackPulse/Terraform-Composition-Patterns.git
mkdir -p .claude/skills
cp -R Terraform-Composition-Patterns/ai-skills/terraform-* .claude/skills/
```

For another agent, give it the `SKILL.md` file that fits the task.

## Change them for your organisation

The examples use the `PlatformStackPulse` organisation, the `psp` namespace and sample account IDs. Replace them with your own.

Code that an agent writes goes through the same pull request checks as code written by hand. The skills tell the agent never to run `apply`.
