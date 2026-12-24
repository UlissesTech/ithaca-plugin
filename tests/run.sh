#!/usr/bin/env bash
# Feeds the guard tool calls and checks what it decides. No network, no session.
# shellcheck disable=SC2016 # the commands under test are literal text
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export CLAUDE_PLUGIN_DATA="$work/data" GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_CONFIG_NOSYSTEM=1
export CLAUDE_PLUGIN_OPTION_PR_MODE=draft CLAUDE_PLUGIN_OPTION_REVIEWER=
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch main

repo="$work/repo"
git init -q "$repo"
echo one >"$repo/a.txt"
git -C "$repo" add a.txt
git -C "$repo" commit -qm first
git -C "$repo" checkout -qb feature
other="$work/other"
git init -q "$other"
git -C "$other" config ithaca.pr push
printf 'Adds the export.\n' >"$repo/body.md"
printf 'Adds it.\n\nCo-Authored-By: Someone <x@example.com>\n' >"$repo/bad.md"

pass=0 fail=0
report() { # <want> <got> <what>
  if [ "$1" = "$2" ]; then pass=$((pass + 1)); else
    fail=$((fail + 1)); printf 'FAIL want %s, got %s: %s\n' "$1" "$2" "$3"
  fi
}
decision() { # stdin: the guard's output; prints decision:rule
  local d
  d="$(jq -r '.hookSpecificOutput.permissionDecision // empty')"
  if [ -z "$d" ]; then echo allow; else echo "$d:$(tail -1 "$CLAUDE_PLUGIN_DATA/hooks.log" | cut -f3)"; fi
}
t() { # <want> <command>
  report "$1" "$(jq -cn --arg c "$2" --arg d "$repo" '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}' |
    "$BASH" "$root/scripts/guard.sh" | decision)" "$2"
}
m() { # <want> <tool> <input json>
  report "$1" "$(jq -cn --arg t "$2" --argjson i "$3" --arg d "$repo" '{tool_name: $t, cwd: $d, tool_input: $i}' |
    "$BASH" "$root/scripts/guard.sh" | decision)" "$2 $3"
}

# Pull requests
t allow 'gh pr create --draft --title "Add export" --body "Adds it."'
t allow 'gh pr create -d -t "Add export" -F body.md'
t allow 'gh pr create -dt "Add export" -b "x"'
t deny:pr-draft 'gh pr create --title "Add export" --body "Adds it."'
t deny:pr-draft 'gh pr create --title "Use --draft" --body "--draft"'
t deny:pr-draft 'gh pr create --draft=false --title x --body y'
t deny:pr-draft 'git push -u origin feature && gh pr create --fill'
t deny:pr-draft 'GH_TOKEN=x gh -R o/r pr create --fill'
t deny:pr-draft "bash -c 'gh pr create --fill'"
t deny:pr-draft 'url=$(true); if true; then gh pr create --fill; fi'
t deny:pr-mode "cd $other && gh pr create --draft --fill"
t deny:attribution 'gh pr create -d -t x -F bad.md'
t deny:attribution 'gh pr create -d -t x --body-file=bad.md'
t deny:attribution $'gh pr create --draft --title x --body "$(cat <<\'EOF\'\nIt\'s "done" (mostly).\n\nGenerated with [Claude Code](https://claude.com)\nEOF\n)"'
t allow $'gh pr create --draft --title x --body "$(cat <<\'EOF\'\nIt\'s "done" (mostly.\nEOF\n)"'
t deny:pr-draft $'gh pr create --title x --body "$(cat <<\'EOF\'\nIt\'s "done" (mostly.\nEOF\n)"'
t deny:attribution $'cat >new.md <<EOF\nText\nCo-Authored-By: X <x@example.com>\nEOF\ngh pr create -d -t x -F new.md'
t deny:ticket-number 'gh pr create -d -t "Ticket 05: export" -b x'
t allow 'gh pr create -d -t "ABC-7012 export" -b "Follows #12"'
t deny:model-name 'gh pr edit 3 --body "Written by Claude Opus"'
t deny:secret 'gh pr comment 3 --body "use ghp_''abcdefghijklmnopqrstuvwxyz0123"'
t ask:pr-ready 'gh pr ready 3'
t allow 'gh pr ready 3 --undo'
t allow 'gh pr view 3 --json body'
t allow 'gh pr checks'

# Merges
t ask:merge 'gh pr merge 3 --squash'
t ask:merge 'gh pr checks 3 && gh pr merge 3'
t ask:merge 'gh api -X PUT repos/o/r/pulls/3/merge -f merge_method=squash'
t ask:merge "gh api graphql -f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'"
t ask:merge 'git checkout main; git merge feature'
t allow 'git merge origin/main'
t allow 'git checkout main -- a.txt && git merge x'
t ask:push-base 'git switch main && git push'
t allow 'gh api repos/o/r/pulls/3/merge'
t deny:pr-draft 'gh api repos/o/r/pulls -f title=x -f head=feature -f base=main'
t allow 'gh api repos/o/r/pulls -f title=x -f head=feature -f base=main -F draft=true'
t deny:attribution 'gh api repos/o/r/pulls -f title=x -F draft=true -F body=@bad.md'
t allow 'gh api repos/o/r/pulls'
t allow 'echo "gh pr merge 3"'
t allow $'cat >notes.md <<\'EOF\'\ngh pr merge 3\ngit push --force\nEOF'
t allow 'grep -rn "gh pr merge" docs # then gh pr merge'

# Pushes
t allow 'git push -u origin feature'
t allow 'git push'
t allow 'git push origin HEAD 2>&1 | tail -3'
t ask:push-base 'git push origin main'
t ask:push-base 'git push origin HEAD:main'
t ask:push-base 'git push origin feature:refs/heads/main'
t deny:force-push 'git push --force-with-lease'
t deny:force-push 'git push -uf origin feature'
t deny:force-push 'git push origin +feature'
t ask:delete-branch 'git push origin :feature'
t ask:delete-branch 'git push --delete origin feature'
t ask:push-base "git -C $other push"
t ask:push-base "cd $other
git push"
git -C "$other" config ithaca.pr none
t deny:push-mode "cd $other && git push origin feature"

# Commits
t allow 'git commit -m "Add export"'
t allow 'git commit -am "Fix the ticket list, 3 rows"'
t deny:attribution $'git commit -m "Add export\n\nCo-Authored-By: X <x@example.com>"'
t deny:attribution $'git commit -m "$(cat <<\'EOF\'\nAdd export\n\nCo-authored-by: X <x@example.com>\nEOF\n)"'
t deny:attribution 'git commit -m x --trailer "Co-authored-by: X"'
t deny:attribution 'git commit --amend -F bad.md'
t deny:ticket-number 'git commit -am"ticket #5"'
t deny:attribution $'git commit -F - <<EOF\nAdd\n\nClaude-Session: x\nEOF'
printf 'key = "AKIA%s"\n' ABCDEFGHIJKLMNOP >"$repo/a.txt"
t allow 'git commit -m "Not staged"'
t deny:secret 'git commit -am "Add key"'
t deny:secret 'git add -A && git commit -m "Add key"'
git -C "$repo" add a.txt
t deny:secret 'git commit -m "Add key"'
git -C "$repo" reset -q --hard

# Deploys
t ask:deploy 'terraform -chdir=infra apply -auto-approve'
t allow 'terraform plan -out=apply'
t ask:deploy 'kubectl -n app apply -f x.yaml'
t allow 'kubectl get pods'
t allow 'kubectl apply --dry-run=client -f x.yaml'
t ask:deploy 'sudo -n helm upgrade app ./chart'
t ask:deploy 'gh workflow run deploy.yml'
t ask:deploy 'timeout 60 terragrunt run-all apply'

# Azure DevOps
t deny:pr-draft 'az repos pr create --title x --description y'
t allow 'az repos pr create --draft true --title x --description "one" "two"'
t deny:attribution 'az repos pr create --draft --title x --description "one" "Co-authored-by: X"'
t ask:merge 'az repos pr update --id 3 --status completed'
t ask:merge 'az repos pr update --id 3 --auto-complete true'

# GitLab
t deny:pr-draft 'glab mr create --fill --yes'
t allow 'glab mr create --draft -t "Add export" -d "Adds it." -b main --yes'
t allow 'glab mr create -t "Draft: add export" -d x'
t deny:pr-draft 'glab mr create -t x -d "Draft: no"'
t deny:pr-draft "glab -R g/p mr new --title x --description y"
t deny:attribution 'glab mr create --draft -t x --description-file bad.md'
t deny:attribution 'glab mr create --draft -t x -d "Co-authored-by: X"'
t deny:ticket-number 'glab mr update 3 -t "Ticket 05"'
t deny:attribution 'glab mr note 3 -m "Generated with Claude"'
t deny:pr-mode "cd $other && glab mr create --draft --fill"
t ask:merge 'glab mr merge 3 --squash -d --yes'
t ask:merge 'glab mr accept 3'
t deny:attribution 'glab mr merge 3 --squash --squash-message "Co-authored-by: X"'
t ask:merge 'glab mr create --draft -t x -d y --auto-merge'
t ask:pr-ready 'glab mr update 3 --ready'
t ask:pr-ready 'glab mr update 3 -r'
t allow 'glab mr view 3'
t allow 'glab mr create --draft -t x -d y -m 12'
t ask:merge 'glab api -X PUT projects/1/merge_requests/3/merge'
t deny:pr-draft 'glab api projects/1/merge_requests -f title=x -f source_branch=feature'
t allow 'glab api projects/1/merge_requests -f "title=Draft: x" -f source_branch=feature'
t allow 'glab api projects/1/merge_requests'
t ask:deploy 'glab ci run -b main'
t allow 'glab ci status'
t deny:pr-draft 'git push -o merge_request.create origin feature'
t allow 'git push -o merge_request.create -o merge_request.draft origin feature'
t allow 'git push --push-option=merge_request.create --push-option=merge_request.draft origin feature'
t ask:merge 'git push -o merge_request.auto_merge origin feature'
t allow 'git push -o ci.skip origin feature'

# Settings of one repository
git -C "$repo" config ithaca.mergeMethod squash
t ask:merge 'gh pr merge 3 --squash'
t ask:merge 'gh pr merge 3 -s'
t deny:merge-method 'gh pr merge 3 --merge'
t deny:merge-method 'gh pr merge 3 --rebase'
t allow 'gh pr merge 3 --disable-auto'
t ask:merge 'gh api -X PUT repos/o/r/pulls/3/merge -f merge_method=squash'
t deny:merge-method 'gh api -X PUT repos/o/r/pulls/3/merge'
t ask:merge 'glab mr merge 3 --squash'
t deny:merge-method 'glab mr merge 3'
t ask:merge 'glab api -X PUT projects/1/merge_requests/3/merge -f squash=true'
t ask:merge 'az repos pr update --id 3 --status completed --squash true'
t deny:merge-method 'az repos pr update --id 3 --status completed'
git -C "$repo" config --unset ithaca.mergeMethod
git -C "$repo" config ithaca.prLimit 20
t allow 'gh pr create -d -t x -b "Twenty characters..."'
t deny:pr-length 'gh pr create -d -t x -b "More than twenty characters"'
t deny:pr-length 'az repos pr create --draft --title x --description "eleven char" "eleven char"'
t deny:pr-length 'glab mr create --draft -t x -d "More than twenty characters"'
t allow 'gh pr create --draft --title x --body-file body.md --label long-label-name'
t allow 'git commit -m "A commit message may be as long as it likes"'
git -C "$repo" config --unset ithaca.prLimit
git -C "$repo" config ithaca.pr open
t allow 'gh pr create -t x -b y'
t allow 'glab mr create -t x -d y'
t allow 'gh pr ready 3'
t ask:merge 'gh pr merge 3 --squash'
git -C "$repo" config --unset ithaca.pr

# MCP tools
m deny:pr-draft mcp__github__create_pull_request '{"title":"x","body":"y"}'
m allow mcp__github__create_pull_request '{"title":"x","body":"y","draft":true}'
m deny:attribution mcp__github__create_pull_request '{"title":"x","body":"Co-authored-by: X","draft":true}'
m ask:merge mcp__github__merge_pull_request '{"pullNumber":3}'
m ask:pr-ready mcp__github__update_pull_request '{"pullNumber":3,"draft":false}'
m allow mcp__other__search '{"q":"merge"}'

# A question never hides a refusal in the same command
t deny:pr-draft 'git push origin main && gh pr create --fill'

# Skipping hooks and going past branch rules
t deny:skip-hooks 'git commit --no-verify -m x'
t deny:skip-hooks 'git commit -nm x'
t deny:skip-hooks 'git -c core.hooksPath=/dev/null commit -m x'
t deny:skip-hooks 'git push --no-verify'
t deny:merge-bypass 'gh pr merge 3 --squash --admin'
t deny:merge-bypass 'az repos pr update --id 3 --status completed --bypass-policy true'
t deny:attribution 'gh pr merge 3 --squash --body "Co-authored-by: X"'
t deny:force-push 'gh api -X PATCH repos/o/r/git/refs/heads/x -f sha=1 -F force=true'

# Files that hold secrets
echo x >"$repo/.env"; echo x >"$repo/.env.example"; echo x >"$repo/server.key"
t deny:secret-file 'git add .env && git commit -m x'
t deny:secret-file 'git add -A && git commit -m x'
t allow 'git add .env.example && git commit -m x'
git -C "$repo" add server.key
t deny:secret-file 'git commit -m x'
git -C "$repo" rm -q --cached server.key
rm "$repo/.env" "$repo/.env.example" "$repo/server.key"
printf 'k = "AKIA%s"\n' ABCDEFGHIJKLMNOP >"$repo/new.txt"
t deny:secret 'git add new.txt && git commit -m x'
rm "$repo/new.txt"

# Inside $( )
t ask:merge 'out=$(gh pr merge 3)'
t ask:merge 'echo "done: $(gh pr merge 3)"'
t allow "echo '\$(gh pr merge 3)'"
t allow 'echo $((1 + 2))'

# Clouds and remote machines
t allow 'aws --profile dev ec2 describe-instances'
t ask:deploy 'aws --profile dev ec2 terminate-instances --instance-ids i-1'
t allow 'aws s3 cp s3://b/k .'
t ask:deploy 'aws s3 cp k s3://b/k'
t ask:read-secret 'aws secretsmanager get-secret-value --secret-id x'
t allow 'TOKEN=$(aws secretsmanager get-secret-value --secret-id x) ./run'
t allow 'az group list -o table'
t ask:deploy 'az group delete --name x --yes'
t allow 'az aks get-credentials -n x -g y'
t allow 'az rest --method get --url https://example.com'
t ask:deploy 'az rest --method PUT --url https://example.com'
t ask:read-secret 'az keyvault secret show --name x --vault-name y'
t allow 'az repos pr list'
t allow 'gcloud compute instances describe x --zone y'
t ask:deploy 'gcloud compute instances delete x --zone y'
t ask:read-secret 'op read op://v/i/f'
t allow 'curl -H "Authorization: Bearer $(op read op://v/i/f)" https://example.com'
t allow 'kubectl get secrets'
t ask:read-secret 'kubectl get secret x -o yaml'
t ask:deploy 'ssh -p 22 host "sudo systemctl restart app"'
t allow 'ssh host uptime'
t allow 'systemctl --user restart x'
t allow 'terragrunt plan'
t allow 'terraform state list'
t ask:deploy 'terraform state rm x'

# Worktrees
git -C "$repo" worktree add -q "$repo/.claude/worktrees/clean" -b clean
git -C "$repo" worktree add -q "$repo/.claude/worktrees/dirty" -b dirty
echo x >"$repo/.claude/worktrees/dirty/new.txt"
t allow 'git worktree remove .claude/worktrees/clean'
t deny:dirty-worktree 'git worktree remove --force .claude/worktrees/dirty'
t deny:dirty-worktree 'git worktree remove -f dirty'
t deny:dirty-worktree 'rm -rf .claude/worktrees/dirty/'
t deny:dirty-worktree 'rm -rf .claude/worktrees/*'
t deny:dirty-worktree 'rm -rf .claude'
t allow 'rm -rf .claude/worktrees/clean'
t allow 'rm -f .claude/worktrees/dirty/new.txt'
main="$repo"
repo="$main/.claude/worktrees/dirty"
m deny:dirty-worktree ExitWorktree '{"action":"remove","discard_changes":true}'
m allow ExitWorktree '{"action":"keep"}'
repo="$main/.claude/worktrees/clean"
m allow ExitWorktree '{"action":"remove"}'
repo="$main"

# Settings of a repository
git -C "$repo" config ithaca.pr ask
t ask:pr-create 'gh pr create -d -t x -b y'
t deny:pr-draft 'gh pr create -t x -b y'
git -C "$repo" config --unset ithaca.pr
git -C "$repo" config ithaca.modelNames true
t allow 'gh pr create -d -t "Try Claude Opus" -b y'
t deny:attribution 'gh pr create -d -t x -b "Generated with [Claude Code](x)"'
git -C "$repo" config --unset ithaca.modelNames
git -C "$repo" config ithaca.approvedMerge true
t allow 'gh pr merge 3 --squash'
t deny:merge-bypass 'gh pr merge 3 --admin'
t ask:push-base 'git push origin main'
git -C "$repo" config --unset ithaca.approvedMerge

# Reviewer
git -C "$repo" config ithaca.reviewer someone
t deny:pr-reviewer 'gh pr create -d -t x -b y'
t allow 'gh pr create -d -t x -b y --reviewer someone,else'
t allow 'gh pr create -d -t x -b y -r someone'

# Without jq nothing is let through unchecked
mkdir "$work/nojq"
for c in bash cat dirname grep git awk; do ln -s "$(command -v "$c")" "$work/nojq/$c"; done
echo '{"tool_name":"Bash","tool_input":{"command":"git push"}}' | PATH="$work/nojq" "$BASH" "$root/scripts/guard.sh" 2>/dev/null
report 2 $? "no jq"
printf '#!/bin/sh\nexit 1\n' >"$work/awk" && chmod +x "$work/awk"
echo '{"tool_name":"Bash","tool_input":{"command":"git push"}}' | PATH="$work:$PATH" "$BASH" "$root/scripts/guard.sh" 2>/dev/null
report 2 $? "awk fails"

# Session start
start="$(CLAUDE_PROJECT_DIR="$repo" "$BASH" "$root/scripts/session-start.sh")"
case "$start" in *"drafts only. Request a review from someone."*) r=ok ;; *) r="$start" ;; esac
report ok "$r" "session start names the mode and the reviewer"
started() { CLAUDE_PROJECT_DIR="$1" "$BASH" "$root/scripts/session-start.sh"; }
has() { # <want yes|no> <text> <part> <what>
  case "$2" in *"$3"*) report "$1" yes "$4" ;; *) report "$1" no "$4" ;; esac
}
mkdir -p "$repo/.scratch"
echo "Only dev is ours." >"$repo/.scratch/project.md"
has yes "$(started "$repo")" "Only dev is ours." "session start prints the project's rules"
git -C "$repo" worktree add -q "$work/tree" -b tree
has yes "$(started "$work/tree")" "Only dev is ours." "a worktree gets the main checkout's rules"
git -C "$other" config ithaca.project "$repo/.scratch/project.md"
has yes "$(started "$other")" "Only dev is ours." "a second repository names the project's file"
git -C "$repo" config ithaca.mergeMethod squash
git -C "$repo" config ithaca.prLimit 4000
has yes "$(started "$repo")" "Merges here use squash." "session start names the merge method"
has yes "$(started "$repo")" "at most 4000 characters" "session start names the limit"
printf '%07000d' 0 >"$repo/.scratch/project.md"
has yes "$(started "$repo")" "The file goes on" "a long file is cut, and says so"
git -C "$repo" add -f .scratch/project.md
has no "$(started "$repo")" "Rules of this project" "a committed project file is passed over"
git -C "$repo" rm -q --cached .scratch/project.md
report session-start "$(tail -1 "$CLAUDE_PLUGIN_DATA/hooks.log" | cut -f2)" "session start is logged"

# The public check
pub="$work/pub"
mkdir "$pub"
p() { # <want exit> <file text> <what>
  printf '%s\n' "$2" >"$pub/f.txt"
  DENY_NAMES=$'acmecorp\n# note' "$root/tests/public-check.sh" "$pub" 2>/dev/null
  report "$1" $? "public check: $3"
}
p 0 'plain text, git@github.com, a@example.com' clean
p 1 'mail me: a@real''mail.net' email
p 1 'host 192.168''.1.4' address
p 1 'for AcmeCorp only' name
p 1 'AKIA''ABCDEFGHIJKLMNOP' secret

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
