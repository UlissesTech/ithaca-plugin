#!/usr/bin/env bash
# Refuses files this public repository must never hold: secrets, email
# addresses, private network addresses, deny-listed names, and file kinds the
# plugin directory rejects.
#   tests/public-check.sh [folder]     default: this repository's tracked files
# The deny list is DENY_NAMES (one name per line) or the file .git/deny-names.
# Lines are named, never printed, so a secret doesn't land in a log.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$root/scripts/lib.sh"
tree="${1:-$root}"

failed=0
refuse() { printf 'public-check: %s\n' "$*" >&2; failed=1; }

names="${DENY_NAMES:-}"
if [ -z "$names" ]; then
  list="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/deny-names" || list=""
  [ ! -f "$list" ] || names="$(cat "$list")"
fi
names="$(printf '%s\n' "$names" | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep . || true)"
[ -n "$names" ] || echo "public-check: warning: no deny list, client names are not checked" >&2

lines() { grep -nIE "$1" "$2" | cut -d: -f1 || true; }

count=0
while IFS= read -r -d '' file; do
  file="${file#./}"
  path="$tree/$file"
  count=$((count + 1))
  if [ -L "$path" ]; then refuse "$file: symlink"; continue; fi
  [ -f "$path" ] || continue
  [ "$(wc -c <"$path")" -lt 262144 ] || refuse "$file: 256 KiB or larger"
  case "$file" in
    bin/*) refuse "$file: no top-level bin/ in a plugin" ;;
    .gitmodules | *.DS_Store) refuse "$file: not allowed in a plugin" ;;
    *.png | *.jpg) continue ;;
  esac
  if [ -s "$path" ] && ! grep -qI . "$path"; then refuse "$file: binary file"; continue; fi
  if has_secret <"$path"; then refuse "$file: looks like it holds a secret"; fi
  # shellcheck disable=SC2013 # line numbers, one word each
  for n in $(grep -noIE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$path" |
    grep -vE '@users\.noreply\.github\.com$|@example\.(com|org)$|:git@' | cut -d: -f1); do
    refuse "$file:$n: email address"
  done
  for n in $(lines '(^|[^0-9.])(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01])|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))\.[0-9]{1,3}\.[0-9]{1,3}|\.ts\.net' "$path"); do
    refuse "$file:$n: private network address"
  done
  for n in $(printf '%s\n' "$names" | grep . | grep -niwIFf - "$path" | cut -d: -f1); do
    refuse "$file:$n: deny-listed name"
  done
  if [ -n "$names" ] && grep -qiF -e "$names" <<<"$file"; then refuse "deny-listed name in a file's path"; fi
done < <(if [ $# -gt 0 ]; then cd "$tree" && find . -type f -print0 -o -type l -print0; else git -C "$tree" ls-files -z; fi)

[ "$count" -le 512 ] || refuse "$count files; a plugin holds at most 512"
[ "$count" -gt 0 ] || refuse "no files to check"
exit "$failed"
