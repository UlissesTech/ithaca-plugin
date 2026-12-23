# Ithaca

House rules for Claude Code sessions, enforced by hooks rather than by asking nicely. A session can open draft pull requests and push its own branch. Merging, force-pushing and deploying stop and wait for you.

It also ships a skill that says how to keep ticket boards as plain files in a repository's ignored `.scratch/` folder, so a plan outlives the session that wrote it.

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
| A session starts | `scripts/session-start.sh` | Prints the rules below into the session |
| Before a Bash command or an MCP tool | `scripts/guard.sh` | Allows, refuses or asks |

Neither makes a network call, installs anything, changes a setting or sends data anywhere. The guard reads the command, any message or body file it names, the repository's git config and the diff being committed. It uses `scripts/split-command.awk` to split the command.

Both write to `hooks.log` in the plugin's data folder: the time, the decision, the rule and the folder, never the command. That log is the way to see that the plugin loaded: every session adds a `session-start` line.

## Rules

Refused, with the reason given to the session so it can fix the command:

- a pull request that isn't a draft, or any pull request where the repository takes none
- a commit message or pull request text with a co-author line, a "generated with" line or a session link
- the same texts naming an AI model or a board's ticket number
- text or committed changes that look like they hold a secret

Asks you first:

- merging a pull request, turning on auto-merge, or merging into the base branch
- pushing to the base branch, force-pushing, or deleting a remote branch
- taking a pull request out of draft
- deploying: `terraform apply`, `kubectl apply`, `helm upgrade`, `argocd app sync`, starting a pipeline, and similar

Pull requests are read from `gh`, `gh api`, `az repos` and GitHub MCP tools.

The guard catches habits, not intent. It reads commands as they are typed, so a script that merges inside itself gets past it. Keep branch protection on. Hooks run in Claude Code and Cowork, not in chat.

## Settings

The plugin asks for two options, and a repository can override each in its own git config, which is never committed:

| Option | Git config | Values |
| --- | --- | --- |
| Pull request mode | `ithaca.pr` | `draft` (default), `push` (branches only), `none` (nothing leaves the machine) |
| Reviewer | `ithaca.reviewer` | The login every new pull request must ask for. Empty: no check |
| | `ithaca.base` | The base branch, when it isn't the remote's default |

```bash
git config ithaca.pr push
```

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
