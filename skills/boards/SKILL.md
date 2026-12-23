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
    board.md                 what a new thread reads first
    issues/<NN>-<slug>.md    one file per ticket
```

- `<board>` is the issue key in lower case (`abc-123`), or a short slug when there is none.
- `.scratch/` is never committed. If `git check-ignore -q .scratch/x` fails, add `.scratch/` to `.git/info/exclude` in the main checkout. Leave the repository's own `.gitignore` alone.
- Work across repositories is one board per repository, under the same name.
- If the board exists, add to it: numbering goes on from its highest ticket, and no ticket is renumbered.

## board.md

The goal, what has to be true for the work to be done, the decisions taken and why, and a table of the tickets with their status. Then one short section per batch, the tickets that a single test on the deployed environment proves together:

```markdown
## Batch: dev-pipeline

Tickets: 01, 02, 04

- Push a tag → the pipeline runs green
- Open /health on dev → 200 with the new build
```

## A ticket

```markdown
# 03: Export button on the report page

**What to build:** what works when this is done, from the user's side.

**Parent:** abc-123

**Repo:** <directory name>

**Blocked by:** 01, 02

**Owner:** me

**Status:** ready

- [ ] The button downloads the filtered rows. Check: `test_export`, and by hand on /reports

**Deployed:**
```

- **Criteria:** each says how it is checked: a test, a command, or a step by hand. Where there is no test suite, name the real command.
- **Blocked by:** ticket numbers, `<repo>:<NN>` for another repository's board, or `None`. A blocker you can't find counts as open.
- **Owner:** `me` marks the developer's own ticket. Start it only when they name it. Leave the line out otherwise.
- **Parent:** leave the line out when there is no issue key.
- **Status:** `ready`, `in-progress`, `in-review` (its pull request is open), `merged`, `done` or `dropped`.
- **Deployed:** `ok <date>`, or `red <date>` with a note. Written when the developer says so.

A ticket is one change in one repository. A dropped ticket stays in its place with the reason, and no longer blocks anything.

## Working a ticket

1. Read the ticket, `board.md` and `.scratch/answers.md`. Start only when nothing blocks it: a blocker is over once it is `merged`, `done` or `dropped`, unless the ticket says it needs the deploy.
2. Set `in-progress` and add `**Branch:** <branch>`, so no other thread takes it.
3. Tick each criterion when you have seen it hold, not when the code is written.
4. When the pull request opens, set `in-review` and add `**PR:** <url>`. When it merges, set `merged`.
5. Set `done` only with `**Deployed:** ok`. After `red`, write a fix ticket or propose a new scope. Work with nothing to merge is `done` on the developer's word, with the reason.

Read a file again just before you change it, since another thread may have written to it. Change only the lines that are yours.

The scope is the developer's. When a ticket turns out wrong, show what you would add, change, split or drop, and change the files once they agree.

## Answers

When the developer decides something, add it to `.scratch/answers.md` in their exact words, with the date and the ticket. Look there before asking: a question is asked once.

Never write a secret's value in any of these files. Write where it is kept.

## In commits and pull requests

Ticket numbers are for this folder only. Readers of the pull request know the issue key, so name that.
