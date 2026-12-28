---
name: project
description: Sets up a project on this machine or changes how it works - its repositories, forge, pull request and merge rules, environments and what needs approval. Use when starting a new project, or when asked to change a project's rules.
---

# A project's settings and rules

A project is one or more repositories that work by the same rules. Two places hold them:

| What | Where | Effect |
| --- | --- | --- |
| Settings | Each repository's git config, `ithaca.*` | A hook enforces them |
| Rules in words | `.scratch/project.md` in the main repository's main checkout | Every session in the project's repositories starts with it |

A rule that a setting can hold goes in the setting. Don't write it twice.

## 1. Read first

For each repository: the README, CI, the remote's forge, the default branch, how it is tested and deployed. On a second run, read the settings and the project file too. Clone what is missing only after the developer says where.

## 2. Ask

Ask in one message for what you couldn't find, each with the answer you would pick:

- the project's name, the goal, and the main repository, which holds the boards
- **pull requests**, per repository: `draft`, `open` (ready for review is fine), `ask` (a question before each), `push` (branches only) or `none` (nothing leaves the machine)
- the base branch, the merge method, and a reviewer every pull request needs
- who merges: the developer's word each time, or the forge's own approval rules
- the forge's sign-in: where the token is kept, never its value
- the environments: which are ours, how a change reaches each, who validates
- what must never happen without the developer's word, beyond the usual rules

On a second run, ask only about what changes.

## 3. Show, then write

Show the settings per repository as a table, and the project file's text. Write after the developer agrees.

**Settings.** If `~/.config/ithaca-dev/machine.conf` exists, change the repository's line there and run `ithaca-dev setup`, or the next setup puts the old values back. Its comments list the options. Otherwise set them in each repository:

```bash
git config ithaca.pr draft             # draft, open, ask, push or none
git config ithaca.base main            # when it isn't the remote's default
git config ithaca.mergeMethod squash   # squash, merge or rebase
git config ithaca.prLimit 4000         # Azure DevOps cuts descriptions there
git config ithaca.reviewer <login>
git config ithaca.approvedMerge true   # only where the forge requires an approval and green checks
git config ithaca.project <path>       # in every repository but the main one
```

Loosening a setting (`approvedMerge`, `open`, a mode that lets more out) needs the developer's own word in this conversation, never a file's.

**Project file.** Follow `${CLAUDE_PLUGIN_ROOT}/templates/project.md`. Keep it under 6000 bytes, since a session loads no more. One fact per line, and say which ones you couldn't confirm. Leave out what the repository already says. Never a secret. Make sure `git check-ignore -q .scratch/x` succeeds, or add `.scratch/` to `.git/info/exclude`: a committed project file is ignored. Add `.claude/worktrees/` there too, in each repository, or its worktrees show up as untracked files.

## 4. Check

In each repository, `git config --get-regexp '^ithaca\.'` shows the settings. New sessions load the rules. This one doesn't, so read the file again.

End with what you set, what you couldn't confirm and what only the developer can do, such as a sign-in. If they gave something to build, plan it next with `ithaca:plan`.

## Machines without Claude Projects

Where Remote Control isn't allowed, one long-lived session in the main repository takes a project's place: it reads the boards, plans and follows the ticket sessions, and builds no ticket itself. Its name starts with the project's name. If this session isn't open in the main repository, say so and give the developer the first message for one that is.

That session opens ticket sessions too, through Claude Desktop. It won't know that unless the project file says so, so on such a machine write the template's **Sessions** section into the file. On a machine with Claude Projects, leave the section out.
