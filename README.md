# Ithaca

House rules for Claude Code sessions, enforced by hooks rather than by asking nicely. A session can open draft pull requests and push its own branch. Merging and deploying stop and wait for you.

It also ships:

- `ithaca:project`, a skill that asks how a project works, then writes its settings and rules
- `ithaca:boards`, a skill for ticket boards kept as plain files in a repository's ignored `.scratch/` folder, so a plan outlives the session that wrote it
- `ithaca:plan`, a skill that settles a piece of work with you and writes those tickets
- `ithaca:reviewer`, an agent that reviews a change before its pull request and edits nothing

## Install

```bash
claude plugin marketplace add UlissesTech/ithaca-plugin
claude plugin install ithaca@ulissestech
```

On a machine that can't reach GitHub, copy this folder over and add it by path: `claude plugin marketplace add ./ithaca-plugin`.

It needs `bash`, `git`, `jq` and `awk`. It installs none of them. Without `jq`, git and pull request commands are refused, because they can't be checked.

## What it runs

Two shell scripts, on the machine where the session runs:

| When | Script | What it does |
| --- | --- | --- |
| A session starts | `scripts/session-start.sh` | Prints the rules below into the session, with the repository's settings and the project's own rules |
| Before a Bash command, an MCP tool or leaving a worktree | `scripts/guard.sh` | Allows, refuses or asks |

Neither makes a network call, installs anything, changes a setting or sends data anywhere. The guard reads the command, any message or body file it names, the repository's git config, its worktrees' status and what is being committed. It uses `scripts/split-command.awk` to split the command.

Both write to `hooks.log` in the plugin's data folder: the time, the decision, the rule and the folder, never the command. That log is the way to see that the plugin loaded: every session adds a `session-start` line.

## Rules

Refused, with the reason given to the session so it can fix the command:

- a pull request that isn't a draft, or any pull request where the repository takes none
- a commit message or pull request text with a co-author line, a "generated with" line or a session link
- the same texts naming an AI model or a board's ticket number
- text or committed changes that look like they hold a secret, and files that usually do (`.env`, `*.pem`, `*.key`, credentials)
- a pull request text longer than the repository takes, and a merge by another method than its own, where those are set
- force-pushing, skipping commit hooks, and merging past branch rules (`--admin`)
- deleting a worktree that has uncommitted changes

Asks you first:

- merging a pull request, turning on auto-merge, or merging into the base branch
- pushing to the base branch, or deleting a remote branch
- taking a pull request out of draft
- writing to a real environment: `terraform apply`, `kubectl apply`, `helm upgrade`, `systemctl restart`, starting a pipeline, and any `aws`, `az` or `gcloud` call that isn't known to only read. Reading, `terraform plan` included, is free
- printing a secret's value into the session, for example with `op read`. Using it inside a command, as in `$(op read ...)`, is free

Pull requests are read from `gh`, `gh api`, `glab`, `glab api`, GitLab's push options, `az repos` and GitHub MCP tools. A GitLab merge request counts as a pull request.

The guard catches habits, not intent. It reads commands as they are typed, so a script that merges inside itself gets past it. Keep branch protection on. Hooks run in Claude Code and Cowork, not in chat.

## Settings

The plugin asks for two options, and a repository can override each in its own git config, which is never committed:

| Option | Git config | Values |
| --- | --- | --- |
| Pull request mode | `ithaca.pr` | `draft` (default), `open` (ready for review is fine too), `ask` (a draft, after a question), `push` (branches only), `none` (nothing leaves the machine) |
| Reviewer | `ithaca.reviewer` | The login every new pull request must ask for. Empty: no check |
| | `ithaca.base` | The base branch, when it isn't the remote's default |
| | `ithaca.approvedMerge` | `true`: merges don't ask. For a repository whose branch rules require your approval and green checks, because the forge is then the only gate. The guard doesn't check that they do |
| | `ithaca.mergeMethod` | `squash`, `merge` or `rebase`: the one way to merge here. Empty: no check |
| | `ithaca.prLimit` | The most characters a pull request text may have, such as `4000` on Azure DevOps |
| | `ithaca.project` | The file with the project's rules, when it isn't this repository's `.scratch/project.md` |
| | `ithaca.modelNames` | `true`: texts may name AI models, for a repository about them. Attribution stays refused |

```bash
git config ithaca.pr push
```

## Projects

What can't be checked by a hook goes in a project file: environments, how a change reaches them, who validates, what needs your word. It is `.scratch/project.md` in the main checkout of the project's main repository, never committed. The project's other repositories point at it with `ithaca.project`. Every session that starts in one of them, worktrees included, gets its text.

`/ithaca:project` asks the questions and writes both the settings and the file. Run it again to change one. `templates/project.md` is the shape of the file.

On a machine without Claude Projects, the file also tells the project's main session how to work: it offers one Claude Desktop session per ticket you name, each in its own worktree, and follows them.

A project file that is committed to the repository is ignored, so a cloned repository can't bring its own rules.

`templates/project-instructions.md` is a starting text for a Claude Project's instructions. The plugin doesn't load it.

## Development

```bash
git config core.hooksPath .githooks
tests/run.sh
claude plugin validate . --profile directory --strict
```

This repository is public. The pre-commit hook and CI refuse secrets, email addresses, private addresses and the names listed in a deny list kept outside the repository: one name per line in `.git/deny-names`, and the `DENY_NAMES` Actions secret.

Raise `version` in `.claude-plugin/plugin.json` with every release. Installed copies don't update without it.

## License

MIT
