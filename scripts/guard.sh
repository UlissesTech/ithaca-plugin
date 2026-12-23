#!/usr/bin/env bash
# PreToolUse: refuses or asks about commits, pushes, pull requests, merges and
# deploys. Reads the tool call on stdin, prints a decision, changes nothing and
# calls no network. README.md lists every rule.
root="$(cd "$(dirname "$0")/.." && pwd)" || exit 2
# shellcheck source=scripts/lib.sh
. "$root/scripts/lib.sh"

input="$(cat)"
if ! command -v jq >/dev/null 2>&1; then
  if printf '%s' "$input" | grep -qE 'git|gh |az |merge|pull_request'; then
    echo "ithaca: jq is not installed, so this command can't be checked. Install jq first." >&2
    exit 2
  fi
  exit 0
fi

field() { printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null; }

tool="$(field .tool_name)"
start_dir="$(field .cwd)"
[ -d "$start_dir" ] || start_dir="$PWD"
dir="$start_dir"
ask_rule="" ask_reason=""

decide() { # <deny|ask> <rule> <reason>
  log_line "$1" "$2" "$dir"
  jq -cn --arg d "$1" --arg r "ithaca: $3" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  exit 0
}
deny() { decide deny "$1" "$2"; }
# A refusal later in the same command wins over a question, so asks wait.
ask() { [ -n "$ask_rule" ] || { ask_rule="$1"; ask_reason="$2"; }; }

check_text() { # <what> <text>
  if printf '%s\n' "$2" | has_attribution; then
    deny attribution "the $1 has an attribution line (co-author, session link or \"generated with\"). Remove it and run the command again."
  fi
  if [ "$(git -C "$dir" config --type=bool --get ithaca.modelNames 2>/dev/null)" != true ] &&
    printf '%s\n' "$2" | has_model_name; then
    deny model-name "the $1 names an AI model. Remove the name and run the command again."
  fi
  if printf '%s\n' "$2" | has_ticket_number; then
    deny ticket-number "the $1 names a board ticket number, which means nothing to its readers. Name the issue key, pull request or commit instead."
  fi
  if printf '%s\n' "$2" | has_secret; then
    deny secret "the $1 holds something that looks like a secret. Remove the value and say where it is kept."
  fi
}

# has_secret_file reads paths, one per line, on stdin.
check_paths() {
  if has_secret_file; then
    deny secret-file "a file that usually holds secrets (.env, a key or credentials) would be committed. Leave it out."
  fi
}

# A text file made by the same command, or stdin, can't be read yet. The
# command that writes it is checked instead.
check_file() { # <what> <path>
  local path="$2"
  case "$path" in /*) ;; *) path="$dir/$path" ;; esac
  if [ "$2" != - ] && [ -f "$path" ] && [ -r "$path" ]; then
    check_text "$1" "$(cat "$path")"
  fi
  check_text "$1" "$command_text"
}

need_draft() { # <is it a draft: 1 or 0> <reviewers named>
  local mode who
  mode="$(pr_mode "$dir")"
  case "$mode" in
    draft) ;;
    ask) ask pr-create "this repository asks before a pull request is opened. Approve to open this draft." ;;
    push | none) deny pr-mode "this repository takes no pull requests (mode: $mode). Leave the work on its branch and report it." ;;
    *) deny pr-mode "unknown pull request mode \"$mode\". Use draft, ask, push or none." ;;
  esac
  [ "$1" = 1 ] || deny pr-draft "pull requests are opened as drafts only. Add the draft flag."
  who="$(reviewer "$dir")"
  if [ -n "$who" ] && [ "$2" != "-" ]; then
    case ",$2," in
      *",$who,"*) ;;
      *) deny pr-reviewer "request a review from $who when you open the pull request." ;;
    esac
  fi
}

# ithaca.approvedMerge hands this to the forge: its branch rules must require an
# approval and green checks. The guard makes no network call to check them.
ask_merge() {
  if [ "$(git -C "$dir" config --type=bool --get ithaca.approvedMerge 2>/dev/null)" = true ]; then
    log_line allow approved-merge "$dir"
    return
  fi
  ask merge "this merges a pull request. Approve only if you asked for this merge."
}
deny_bypass() { deny merge-bypass "this merges past the branch rules. Report what blocks the merge instead."; }
deny_force() { deny force-push "remote branches are never rewritten. Bring the base in with a merge and push normally."; }
ask_secret() { [ -n "$captured" ] || ask read-secret "this prints a secret's value into the session ($1). Use it inside the command that needs it, or approve."; }
ask_deploy() { ask deploy "this deploys or changes running infrastructure ($1). Approve only if you asked for it."; }

# The branch checked out, or the one an earlier part of the command switches to.
switched=""
current_branch() {
  if [ -n "$switched" ]; then printf '%s' "$switched"; return; fi
  git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null
}

# --- git ----------------------------------------------------------------------

check_git() {
  while [ $# -gt 0 ]; do
    case "$1" in
      -C) [ -d "$(in_dir "$2")" ] && dir="$(in_dir "$2")"; shift 2 || return ;;
      -c)
        case "$2" in core.hooks[Pp]ath=*) deny skip-hooks "commit hooks are never skipped. Fix what the hook reports." ;; esac
        shift 2 || return ;;
      --git-dir | --work-tree | --namespace) shift 2 || return ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  local verb="$1"
  [ $# -gt 0 ] && shift
  case "$verb" in
    add | stage) git_add "$@" ;;
    worktree) git_worktree "$@" ;;
    checkout | switch) git_switch "$@" ;;
    commit) git_commit "$@" ;;
    push) git_push "$@" ;;
    merge) git_merge "$@" ;;
  esac
}

in_dir() { case "$1" in /*) printf '%s' "$1" ;; "~"*) printf '%s' "$HOME${1#\~}" ;; *) printf '%s' "$dir/$1" ;; esac; }

# What git add would stage, for a commit later in the same command.
git_add() {
  local arg paths
  paths=()
  added=1
  for arg in "$@"; do
    case "$arg" in -*) ;; *) paths+=("$arg") ;; esac
  done
  [ ${#paths[@]} -gt 0 ] || paths=(.)
  added_files="$added_files
$(cd "$dir" 2>/dev/null && git ls-files --others --modified --exclude-standard -- "${paths[@]}" 2>/dev/null)"
}

# Succeeds when the folder is a linked worktree with work not committed.
dirty_worktree() {
  [ -f "$1/.git" ] && [ -n "$(git -C "$1" status --porcelain 2>/dev/null | head -1)" ]
}
deny_worktree() { deny dirty-worktree "the worktree ${1##*/} has uncommitted changes. Leave it, and list it for the developer."; }

# check_removal <pattern>: refuses when it covers a worktree with changes.
check_removal() {
  local target="$1" parent tree
  target="$(in_dir "${target%/}")"
  parent="$(cd -P "${target%/*}" 2>/dev/null && pwd)" && target="${parent%/}/${target##*/}"
  if dirty_worktree "$target"; then deny_worktree "$target"; fi
  while IFS= read -r tree; do
    # The pattern is matched as the shell would, so worktrees/* counts.
    # shellcheck disable=SC2053,SC2254
    case "$tree" in
      $target | $target/*) if dirty_worktree "$tree"; then deny_worktree "$tree"; fi ;;
    esac
  done < <(git -C "$dir" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
}

git_worktree() {
  local arg tree
  [ "$1" = remove ] || return
  shift
  for arg in "$@"; do
    case "$arg" in -*) continue ;; esac
    check_removal "$arg"
    # git also takes the last part of a worktree's path.
    while IFS= read -r tree; do
      case "$tree" in */"$arg") if dirty_worktree "$tree"; then deny_worktree "$tree"; fi ;; esac
    done < <(git -C "$dir" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
  done
}

git_switch() {
  local arg name=""
  for arg in "$@"; do
    case "$arg" in
      --) return ;; # restores files
      -*) ;;
      *) [ -n "$name" ] || name="$arg" ;;
    esac
  done
  switched="$name"
}

git_commit() {
  local all="$added" diff staged file
  while [ $# -gt 0 ]; do
    case "$1" in
      --message=* | --trailer=*) check_text "commit message" "${1#*=}" ;;
      --file=*) check_file "commit message" "${1#*=}" ;;
      --message | --trailer) check_text "commit message" "$2"; shift ;;
      --file) check_file "commit message" "$2"; shift ;;
      --all) all=1 ;;
      --no-verify) deny skip-hooks "commit hooks are never skipped. Fix what the hook reports." ;;
      --*) ;;
      -*)
        # Short flags can be joined, with the value attached: -am "text", -m"text".
        local flags="${1#-}"
        while [ -n "$flags" ]; do
          case "$flags" in
            m) check_text "commit message" "$2"; shift; flags="" ;;
            m*) check_text "commit message" "${flags#m}"; flags="" ;;
            F) check_file "commit message" "$2"; shift; flags="" ;;
            F*) check_file "commit message" "${flags#F}"; flags="" ;;
            C | c | t) shift; flags="" ;;
            [CctuS]*) flags="" ;;
            n*) deny skip-hooks "commit hooks are never skipped. Fix what the hook reports." ;;
            *) case "$flags" in a*) all=1 ;; esac; flags="${flags#?}" ;;
          esac
        done ;;
    esac
    [ $# -gt 0 ] && shift
  done
  if [ -n "$all" ]; then
    diff="$(git -C "$dir" diff HEAD --no-ext-diff --no-color -U0 2>/dev/null)"
    staged="$(git -C "$dir" diff HEAD --name-only --diff-filter=d 2>/dev/null)"
  else
    diff="$(git -C "$dir" diff --cached --no-ext-diff --no-color -U0 2>/dev/null)"
    staged="$(git -C "$dir" diff --cached --name-only --diff-filter=d 2>/dev/null)"
  fi
  check_paths <<<"$staged
$added_files"
  while IFS= read -r file; do
    [ -n "$file" ] && [ -f "$dir/$file" ] || continue
    if has_secret <"$dir/$file"; then
      deny secret "$file holds something that looks like a secret. Remove the value before committing."
    fi
  done <<<"$added_files"
  if printf '%s\n' "$diff" | grep '^+' | sed 's/^+//' | has_secret; then
    deny secret "the change being committed holds something that looks like a secret. Remove the value before committing."
  fi
}

git_push() {
  local mode remote="" refs="" ref dst
  mode="$(pr_mode "$dir")"
  [ "$mode" != none ] || deny push-mode "this repository pushes nothing (mode: none). Leave the work on its local branch and report it."
  while [ $# -gt 0 ]; do
    case "$1" in
      --force | --force-with-lease* | --force-if-includes | --mirror) deny_force ;;
      --no-verify) deny skip-hooks "push hooks are never skipped. Fix what the hook reports." ;;
      --delete | --prune) ask delete-branch "this deletes a remote branch. Approve only if you asked for it." ;;
      --all | --branches) ask push-base "this pushes every branch, the base branch included. Approve only if you asked for it." ;;
      --repo | --receive-pack | --exec | --push-option | -o) shift ;;
      --*) ;;
      -*)
        case "$1" in *f*) deny_force ;; esac
        case "$1" in *d*) ask delete-branch "this deletes a remote branch. Approve only if you asked for it." ;; esac ;;
      *'>'* | *'<'*) ;;
      *) if [ -z "$remote" ]; then remote="$1"; else refs="$refs $1"; fi ;;
    esac
    [ $# -gt 0 ] && shift
  done
  [ -n "$refs" ] || refs="HEAD"
  set -f
  for ref in $refs; do
    case "$ref" in
      +*) deny_force ;;
      :*) ask delete-branch "this deletes a remote branch. Approve only if you asked for it." ;;
    esac
    dst="${ref##*:}"
    dst="${dst#refs/heads/}"
    case "$dst" in HEAD | @) dst="$(current_branch)" ;; esac
    if is_base "$dir" "$dst"; then
      ask push-base "this pushes straight to $dst. Approve only if you asked for it."
    fi
  done
  set +f
}

git_merge() {
  local arg
  for arg in "$@"; do
    case "$arg" in --ff-only | --abort | --continue | --quit) return ;; esac
  done
  if is_base "$dir" "$(current_branch)"; then
    ask merge "this merges into $(current_branch). Approve only if you asked for this merge."
  fi
}

# --- GitHub and Azure DevOps --------------------------------------------------

check_gh() {
  while [ $# -gt 0 ]; do
    case "$1" in -R | --repo) shift 2 || return ;; -*) shift ;; *) break ;; esac
  done
  local area="$1" verb="$2"
  case "$area" in
    pr)
      shift 2 || return
      case "$verb" in
        create | new) gh_text pr "$@"; need_draft "$is_draft" "$reviewers" ;;
        edit | comment | review) gh_text pr "$@" ;;
        merge)
          case " $* " in *" --admin "*) deny_bypass ;; esac
          gh_merge_text "$@"
          ask_merge ;;
        ready)
          case " $* " in
            *" --undo "*) ;;
            *) ask pr-ready "this takes a pull request out of draft. Approve only if you asked for it." ;;
          esac ;;
      esac ;;
    api) shift; gh_api "$@" ;;
    workflow) [ "$verb" != run ] || ask_deploy "gh workflow run" ;;
  esac
}

gh_merge_text() {
  while [ $# -gt 0 ]; do
    case "$1" in
      -b | --body | -t | --subject) check_text "merge commit message" "$2"; shift ;;
      --body=* | --subject=*) check_text "merge commit message" "${1#*=}" ;;
      -F | --body-file) check_file "merge commit message" "$2"; shift ;;
      --body-file=*) check_file "merge commit message" "${1#*=}" ;;
    esac
    [ $# -gt 0 ] && shift
  done
}

# Checks the text of a gh pr command; sets is_draft and reviewers.
gh_text() {
  shift
  is_draft=0 reviewers=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --draft | --draft=true) is_draft=1 ;;
      --title | --body) check_text "pull request text" "$2"; shift ;;
      --title=* | --body=*) check_text "pull request text" "${1#*=}" ;;
      --body-file) check_file "pull request text" "$2"; shift ;;
      --body-file=*) check_file "pull request text" "${1#*=}" ;;
      --reviewer) reviewers="$reviewers,$2"; shift ;;
      --reviewer=*) reviewers="$reviewers,${1#*=}" ;;
      --base | --head | --assignee | --label | --milestone | --project | --template | --repo | --add-reviewer) shift ;;
      --*) ;;
      -*)
        local flags="${1#-}"
        while [ -n "$flags" ]; do
          case "$flags" in
            [tb]) check_text "pull request text" "$2"; shift; flags="" ;;
            [tb]*) check_text "pull request text" "${flags#?}"; flags="" ;;
            F) check_file "pull request text" "$2"; shift; flags="" ;;
            F*) check_file "pull request text" "${flags#F}"; flags="" ;;
            r) reviewers="$reviewers,$2"; shift; flags="" ;;
            r*) reviewers="$reviewers,${flags#r}"; flags="" ;;
            [BHalmpTR]) shift; flags="" ;;
            [BHalmpTR]*) flags="" ;;
            d*) is_draft=1; flags="${flags#d}" ;;
            *) flags="${flags#?}" ;;
          esac
        done ;;
    esac
    [ $# -gt 0 ] && shift
  done
}

gh_api() {
  local path="" method="" fields="" draft=0 force=0 value
  while [ $# -gt 0 ]; do
    case "$1" in
      -X | --method) method="$2"; shift ;;
      --method=*) method="${1#*=}" ;;
      -X*) method="${1#-X}" ;;
      -f | -F | --field | --raw-field)
        fields=1
        value="$2"; shift
        case "$value" in
          draft=true) draft=1 ;;
          force=true) force=1 ;;
          body=@* | title=@*) check_file "pull request text" "${value#*=@}" ;;
          body=* | title=* | commit_message=* | commit_title=* | message=*) check_text "text sent to GitHub" "${value#*=}" ;;
          query=*mergePullRequest* | query=*enablePullRequestAutoMerge* | query=*mergeBranch*) ask_merge ;;
          query=*markPullRequestReadyForReview*) ask pr-ready "this takes a pull request out of draft. Approve only if you asked for it." ;;
        esac ;;
      --input)
        # A JSON body: what matters is read from it when the file is there.
        fields=1
        value="$(in_dir "$2")"; shift
        check_file "text sent to GitHub" "$value"
        if [ -f "$value" ] && jq -e '.draft == true' "$value" >/dev/null 2>&1; then draft=1; fi ;;
      -H | --header | -q | --jq | -t | --template | --hostname | -p | --preview | --cache) shift ;;
      -*) ;;
      *) [ -n "$path" ] || path="$1" ;;
    esac
    [ $# -gt 0 ] && shift
  done
  [ -n "$method" ] || { [ -n "$fields" ] && method=POST || method=GET; }
  method="$(printf '%s' "$method" | tr '[:lower:]' '[:upper:]')"
  [ "$method" != GET ] || return
  path="${path%%\?*}"
  case "$path" in
    */pulls/*/merge | */merges | */auto_merge) ask_merge ;;
    */ready_for_review) ask pr-ready "this takes a pull request out of draft. Approve only if you asked for it." ;;
    */pulls) need_draft "$draft" - ;;
    */git/refs/*)
      [ "$force" = 0 ] || deny_force
      ask move-branch "this moves or deletes a remote branch. Approve only if you asked for it." ;;
    */dispatches | */deployments) ask_deploy "GitHub API" ;;
  esac
}

# Command-line tools of the clouds: a call that isn't known to only read asks.

check_az_write() {
  local arg verb=""
  case "$1" in
    login | logout | version | find | rest | config | configure | extension | bicep | cache | upgrade | feedback | interactive | repos | boards | pipelines | devops | artifacts | "" | -*)
      if [ "$1" = rest ]; then
        case " $* " in
          *" --method "[Gg][Ee][Tt]" "* | *" -m "[Gg][Ee][Tt]" "*) ;;
          *" --method "* | *" -m "*) ask_deploy "az rest" ;;
        esac
      fi
      return ;;
    account)
      [ "$2" != get-access-token ] || ask_secret "az account get-access-token"
      return ;;
  esac
  for arg in "$@"; do
    case "$arg" in -*) break ;; *) verb="$arg" ;; esac
  done
  case "$*" in
    "keyvault secret show"* | *" list-keys"* | *" keys list"* | *" show-connection-string"* | "acr credential show"*) ask_secret "az $1 $verb" ;;
    *" --help"* | *" -h"*) ;;
    *) case "$verb" in
        show | show-* | list | list-* | get-* | query | check* | exists | wait | what-if | validate | login | download | tail) ;;
        *) ask_deploy "az $1 $verb" ;;
      esac ;;
  esac
}

check_aws() {
  local service="" op="" last="" arg
  case " $* " in *" --dry-run "* | *" --dryrun "* | *" help "*) return ;; esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --profile | --region | --output | --query | --endpoint-url | --color | --ca-bundle | --cli-*) shift ;;
      --*) ;;
      *) if [ -z "$service" ]; then service="$1"; elif [ -z "$op" ]; then op="$1"; fi; last="$1" ;;
    esac
    [ $# -gt 0 ] && shift
  done
  arg="aws $service $op"
  case "$service $op" in
    "secretsmanager get-secret-value" | "secretsmanager batch-get-secret-value" | "ecr get-login-password" | "sts get-session-token" | "configure export-credentials") ask_secret "$arg" ;;
    "configure "* | "sso "* | "sts "* | "login "* | "logout "* | "eks update-kubeconfig" | "s3 ls" | "s3 presign" | " " | "logs start-query" | "logs stop-query" | "ssm start-session") ;;
    "s3 cp" | "s3 sync") case "$last" in s3://*) ask_deploy "$arg" ;; esac ;;
    *) case "$op" in
        describe* | get-* | list-* | head-* | search* | lookup* | batch-get-* | scan | query | filter-* | tail | wait | select-* | validate-* | estimate-* | simulate-* | detect-* | preview-* | "") ;;
        *) ask_deploy "$arg" ;;
      esac ;;
  esac
}

check_gcloud() {
  local arg words=""
  case "$1" in config | components | info | version | help | topic | init | "") return ;; esac
  case "$*" in
    "auth print-"* | "auth application-default print-"* | "secrets versions access"*) ask_secret "gcloud $1 $2"; return ;;
    "auth "*) return ;;
  esac
  for arg in "$@"; do
    case "$arg" in
      describe | list | list-* | get-* | read | tail | search* | check* | lookup* | wait | diff | --help | -h) return ;;
      -*) ;;
      *) words="$words $arg" ;;
    esac
  done
  ask_deploy "gcloud$words"
}

check_az() {
  local draft=0 who=""
  case "$1 $2 $3" in
    "repos pr create") ;;
    "repos pr update") ;;
    "pipelines run "* | "pipelines build queue" | "deployment "*) ask_deploy "az $1 $2"; return ;;
    *) check_az_write "$@"; return ;;
  esac
  local verb="$3"
  shift 3
  while [ $# -gt 0 ]; do
    case "$1" in
      --draft)
        case "$2" in
          false) [ "$verb" = create ] || ask pr-ready "this takes a pull request out of draft. Approve only if you asked for it." ;;
          *) draft=1 ;;
        esac ;;
      --bypass-policy) [ "$2" = false ] || deny_bypass ;;
      --auto-complete) [ "$2" = false ] || ask_merge ;;
      --status) [ "$2" != completed ] || ask_merge ;;
      --title | --merge-commit-message) check_text "pull request text" "$2" ;;
      --reviewers | --required-reviewers | --optional-reviewers | --description | -d)
        # These take several values.
        local flag="$1"
        while [ $# -gt 1 ]; do
          case "$2" in -*) break ;; esac
          case "$flag" in
            --description | -d) check_text "pull request text" "$2" ;;
            *) who="$who,$2" ;;
          esac
          shift
        done ;;
    esac
    shift
  done
  [ "$verb" != create ] || need_draft "$draft" "$who"
}

# --- one simple command -------------------------------------------------------

check_command() {
  # What runs another command is stepped over, so the command itself is read.
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=*) shift ;;
      command | exec | nohup | time | builtin | then | do | else | if | while | until | '!' | '{') shift ;;
      env | sudo)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in -u | -g | -C | -S) shift 2 || return ;; -* | *=*) shift ;; *) break ;; esac
        done ;;
      xargs)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in -n | -I | -P | -L | -d | -s) shift 2 || return ;; -*) shift ;; *) break ;; esac
        done ;;
      timeout)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in -s | -k) shift 2 || return ;; -*) shift ;; *) break ;; esac
        done
        [ $# -gt 0 ] && shift ;;
      *) break ;;
    esac
  done
  [ $# -gt 0 ] || return
  local name="${1##*/}" arg
  shift
  case "$name" in
    cd | pushd) [ $# -gt 0 ] && [ -d "$(in_dir "$1")" ] && dir="$(in_dir "$1")" ;;
    git) local before="$dir"; check_git "$@"; dir="$before" ;;
    gh) check_gh "$@" ;;
    az) check_az "$@" ;;
    aws) check_aws "$@" ;;
    gcloud) check_gcloud "$@" ;;
    op) case "$1" in read) ask_secret "op read" ;; esac ;;
    rm)
      for arg in "$@"; do
        case "$arg" in -*) ;; *) check_removal "$arg" ;; esac
      done ;;
    ssh)
      # The remote command is what follows the host.
      while [ $# -gt 0 ]; do
        case "$1" in
          -[bcDEeFIiJLlmOopQRSWw]) shift 2 || return ;;
          -*) shift ;;
          *) shift; break ;;
        esac
      done
      [ $# -eq 0 ] || check_script "$*" ;;
    systemctl | service)
      case " $* " in *" --user "*) return ;; esac
      for arg in "$@"; do
        case "$arg" in
          start | stop | restart | reload | try-restart | reload-or-restart | enable | disable | mask | isolate | kill) ask_deploy "$name $arg"; return ;;
        esac
      done ;;
    ansible-playbook) case " $* " in *" --check "* | *" -C "* | *" --syntax-check "* | *" --list-"*) ;; *) ask_deploy "$name" ;; esac ;;
    flux) case "$1" in create | delete | reconcile | resume | suspend | bootstrap | uninstall | install) ask_deploy "flux $1" ;; esac ;;
    bash | sh | zsh)
      while [ $# -gt 1 ]; do
        case "$1" in -*c) check_script "$2"; return ;; esac
        shift
      done ;;
    eval) check_script "$*" ;;
    terraform | tofu | terragrunt | pulumi)
      for arg in "$@"; do
        case "$arg" in
          apply | destroy | up | import | taint | untaint | test | force-unlock | refresh) ask_deploy "$name $arg"; return ;;
          state)
            case " $* " in *" rm "* | *" mv "* | *" push "* | *" replace-provider "*) ask_deploy "$name state" ;; esac
            return ;;
          plan | validate | output | show | init | fmt | preview) return ;;
        esac
      done ;;
    kubectl | oc)
      case " $* " in *" --dry-run"*) return ;; esac
      case " $* " in
        *" get secret"*" -o"* | *" get secret"*" --output"* | *" get secret"*" --template"*) ask_secret "$name get secret" ;;
      esac
      for arg in "$@"; do
        case "$arg" in
          apply | create | delete | replace | patch | scale | rollout | edit | set | drain | cordon | uncordon | taint | label | annotate | expose | run | exec | cp | debug) ask_deploy "$name $arg"; return ;;
          get | describe | logs | diff | explain | version | config | top | auth) return ;;
        esac
      done ;;
    helm | helmfile)
      case " $* " in *" --dry-run"*) return ;; esac
      for arg in "$@"; do
        case "$arg" in
          install | upgrade | uninstall | rollback | delete | apply | sync | destroy) ask_deploy "$name $arg"; return ;;
          template | lint | list | get | show | status | repo | dependency | dep | diff) return ;;
        esac
      done ;;
    argocd) case "$1 $2" in "app sync" | "app delete" | "app rollback") ask_deploy "argocd $1 $2" ;; esac ;;
  esac
}

# What split-command.awk prints for a newline in a word and for a command's end.
newline_mark=$'\035' end_mark=$'\036' inside_mark=$'\034' newline=$'\n'
captured=""
depth=0
check_script() { # <shell text>
  [ "$depth" -lt 4 ] || return
  depth=$((depth + 1))
  local line words split
  words=()
  if ! split="$(printf '%s' "$1" | LC_ALL=C awk -f "$root/scripts/split-command.awk")"; then
    echo "ithaca: awk failed, so this command can't be checked." >&2
    exit 2
  fi
  while IFS= read -r line; do
    if [ "$line" = "$end_mark" ]; then
      check_command "${words[@]}"
      words=()
    elif [ "${line#"$inside_mark"}" != "$line" ]; then
      # What $( ) prints goes into the command, not into the session.
      local outer="$captured"
      captured=1
      line="${line#"$inside_mark"}"
      check_script "${line//$newline_mark/$newline}"
      captured="$outer"
    else
      words+=("${line//$newline_mark/$newline}")
    fi
  done <<<"$split"
  depth=$((depth - 1))
}

# --- tools of a GitHub MCP server ---------------------------------------------

check_mcp() {
  local text draft
  case "$tool" in
    *create_pull_request | *update_pull_request | *merge_pull_request)
      text="$(field '[.tool_input | .title, .body, .commit_title, .commit_message | strings] | join("\n")')"
      check_text "pull request text" "$text" ;;
  esac
  case "$tool" in
    *create_pull_request)
      draft=0
      [ "$(field .tool_input.draft)" != true ] || draft=1
      need_draft "$draft" - ;;
    *update_pull_request)
      if printf '%s' "$input" | jq -e '.tool_input.draft == false' >/dev/null 2>&1; then
        ask pr-ready "this takes a pull request out of draft. Approve only if you asked for it."
      fi ;;
    *merge_pull_request | *enable_pr_auto_merge) ask_merge ;;
  esac
}

added="" added_files=""
case "$tool" in
  ExitWorktree)
    if [ "$(field .tool_input.action)" = remove ] && dirty_worktree "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)"; then
      deny_worktree "$(git -C "$dir" rev-parse --show-toplevel)"
    fi ;;
  Bash)
    command_text="$(field .tool_input.command)"
    check_script "$command_text" ;;
  mcp__*) check_mcp ;;
esac
[ -z "$ask_rule" ] || decide ask "$ask_rule" "$ask_reason"
exit 0
