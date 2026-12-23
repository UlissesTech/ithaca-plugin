---
name: boards
description: Where ticket boards live and how to read and write them. Use when planning work into tickets, picking up or finishing a ticket, recording an answer, or asked what is left on a board.
---

# Ticket boards

A board is a folder of Markdown files on the machine that holds the repository. The plan outlives the thread that wrote it, and any later thread can pick it up. Nothing runs over these files: whoever does the work keeps them true.

## Where

One board per issue key per repository, in the **main checkout**, never in a worktree. A worktree is deleted with its thread. Find the main checkout from anywhere in the repository:

```bash
dirname "$(git rev-parse --path-format=absolute --git-common-dir)"
```

```
.scratch/
  answers.md                 what the developer decided, for every board here
  <board>/
    board.md                 why this work exists and what is left
    issues/<NN>-<slug>.md    one file per ticket
    batches/<name>.md        tickets that one end-to-end test proves together
```

- `<board>` is the issue key in lower case (`abc-123`), or a short slug when there is none.
- `.scratch/` is never committed. If `git check-ignore -q .scratch/x` fails, add `.scratch/` to `.git/info/exclude` in the main checkout. Leave the repository's own `.gitignore` alone.
- Work across repositories is one board per repository, under the same name.
- If the board exists, add to it: numbering goes on from its highest ticket.

## A ticket

```markdown
# 03: Export button on the report page

**What to build:** what works when this is done, from the user's side.

**Parent:** abc-123

**Repo:** <directory name>

**Blocked by:** 01, 02

**Owner:** me

**Tested in:** <batch>

**Status:** ready-for-agent

- [ ] Something a reader can check without asking

## Test plan

- <step on the deployed environment> → <what proves it>

## Answers

- <date> <question>: <answer>
```

- **Blocked by:** ticket numbers, `<repo>:<NN>` for another repository's board, or `None (can start immediately)`.
- **Owner:** `me` marks work only the developer can do. Leave the line out otherwise, and never start such a ticket on your own.
- **Parent** and **Tested in:** leave the line out when there is none.
- **Status:** `ready-for-agent`, `in-progress`, `in-review` (its pull request is open), `resolved` or `dropped`. Add the reason after `dropped`.

A ticket is one change a reviewer can read in one sitting, with criteria that can be checked.

## Working a ticket

1. Read the ticket, `board.md` and `.scratch/answers.md`. Start only when every blocker is `resolved`.
2. Set `in-progress` and add `**Branch:** <branch>`, so no other thread takes it.
3. Tick each criterion when you have seen it hold, not when the code is written.
4. When the pull request opens, set `in-review` and add `**PR:** <url>`.
5. Set `resolved` once it is merged and its test plan passed where it runs. A merged ticket that was never tested stays `in-review`.

Read a file again just before you change it, since another thread may have written to it. Change only the lines that are yours.

## Answers

When the developer decides something, write it under the ticket's `## Answers`. If it holds beyond that ticket, add it to `.scratch/answers.md` too, dated, with the ticket it came from. Look there before asking: a question is asked once.

Never write a secret's value in any of these files. Write where it is kept.

## In commits and pull requests

Ticket numbers are for this folder only. Readers of the pull request know the issue key, so name that.
