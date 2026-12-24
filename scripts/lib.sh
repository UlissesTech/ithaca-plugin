# shellcheck shell=bash
# Shared by the hook scripts; sourced, never run. Works with bash 3.2 (macOS).

# The hook log. It holds times, decisions and rule names, never a command's text.
log_file() {
  printf '%s/hooks.log' "${CLAUDE_PLUGIN_DATA:-${XDG_STATE_HOME:-$HOME/.local/state}/ithaca}"
}

log_line() {
  local file
  file="$(log_file)"
  mkdir -p "${file%/*}" 2>/dev/null || return 0
  printf '%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3" 2>/dev/null >>"$file" || true
}

# setting <dir> <git config key> <plugin option value> <fallback>
# The repository's own git config wins over the plugin's option.
setting() {
  local value
  value="$(git -C "$1" config --get "$2" 2>/dev/null)" || value=""
  printf '%s' "${value:-${3:-$4}}"
}

pr_mode() { setting "$1" ithaca.pr "$CLAUDE_PLUGIN_OPTION_PR_MODE" draft; }
reviewer() { setting "$1" ithaca.reviewer "$CLAUDE_PLUGIN_OPTION_REVIEWER" ""; }

# The branch pull requests go to, or nothing when it can't be told.
base_branch() {
  local base
  base="$(git -C "$1" config --get ithaca.base 2>/dev/null)" ||
    base="$(git -C "$1" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)" || base=""
  printf '%s' "${base#origin/}"
}

# is_base <dir> <branch>
is_base() {
  local base
  base="$(base_branch "$1")"
  if [ -n "$base" ]; then
    [ "$2" = "$base" ] || [ "$2" = main ] || [ "$2" = master ]
  else
    [ "$2" = main ] || [ "$2" = master ]
  fi
}

# The project's rules: the file ithaca.project names, or .scratch/project.md in
# the main checkout. One that is committed came with the repository and isn't
# the developer's, so it is passed over.
project_file() {
  local file main
  file="$(git -C "$1" config --type=path --get ithaca.project 2>/dev/null)" || file=""
  if [ -z "$file" ]; then
    main="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 0
    main="${main%/.git}"
    file="$main/.scratch/project.md"
    ! git -C "$main" ls-files --error-unmatch .scratch/project.md >/dev/null 2>&1 || return 0
  fi
  [ ! -f "$file" ] || printf '%s' "$file"
}

# Each has_* reads text on stdin and succeeds when it finds what it names.
has_attribution() {
  grep -qiE '^[[:space:]]*(co-authored-by|claude-session)[[:space:]]*:|generated (with|by) .{0,3}(claude|cursor|copilot|codex|ai([^[:alnum:]]|$))|made with cursor|claude\.ai/code/session'
}

has_model_name() {
  grep -qiE '(^|[^[:alnum:]])(claude[ -](opus|sonnet|haiku|fable|[0-9])|(opus|sonnet|haiku|fable)[ -]?[0-9]|gpt-[0-9])'
}

# "ticket 05" is a board's own number. An issue key such as ABC-7012 is not one.
has_ticket_number() {
  grep -qiE '(^|[^[:alnum:]_])tickets?[[:space:]]*[-#:]?[[:space:]]*(no\.?[[:space:]]*)?[0-9]{1,3}([^[:alnum:]]|$)'
}

# Paths, one per line. Examples such as .env.example are fine.
has_secret_file() {
  grep -iE '(^|/)(\.env(\.[^/]*)?|[^/]*\.(pem|key|pfx|p12|jks|keystore)|id_(rsa|dsa|ecdsa|ed25519)|credentials(\.json)?|\.netrc|\.pgpass|\.npmrc|[^/]*\.tfstate(\.backup)?)$' |
    grep -qviE '\.(example|sample|template|dist)$'
}

has_secret() {
  grep -qE -e '-----BEGIN [A-Z ]*PRIVATE KEY' \
    -e '(^|[^A-Za-z0-9])(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|glpat-[A-Za-z0-9_-]{20,})' \
    -e '(^|[^A-Za-z0-9])(ops_[A-Za-z0-9_-]{16,}|sk-ant-[A-Za-z0-9_-]{16,}|xox[abprs]-[A-Za-z0-9-]{10,})' \
    -e '(^|[^A-Za-z0-9])(AKIA|ASIA)[A-Z0-9]{16}([^A-Za-z0-9]|$)'
}
