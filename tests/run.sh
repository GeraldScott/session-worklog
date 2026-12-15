#!/usr/bin/env bash
# Exercises worklog.sh against synthetic fixtures in a throwaway git repo. Run: bash tests/run.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
W="$here/../skills/session-worklog/scripts/worklog.sh"
fx="$here/fixtures"
pass=0; fail=0
ok()  { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
expect() { local name="$1" want="$2"; shift 2; "$@" >/dev/null 2>&1; got=$?; [ "$got" = "$want" ] && ok "$name" || bad "$name (exit $got, wanted $want)"; }
has() { local name="$1" pat="$2" out; shift 2; out="$("$@" 2>&1)"; if printf '%s\n' "$out" | grep -Eq -- "$pat"; then ok "$name"; else bad "$name (no /$pat/)"; fi; }

repo="$(mktemp -d)"; trap 'rm -rf "$repo"' EXIT
cp "$fx/WORKLOG.md" "$repo/WORKLOG.md"
git -C "$repo" init -q && git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -qm init
export CLAUDE_PROJECT_DIR="$repo"

has "stamp format" '^[0-9]{4}-[0-9]{2}-[0-9]{2} \([0-9]{2}:[0-9]{2}\)$' bash "$W" stamp
expect "good entry lints clean" 0 bash "$W" lint "$fx/good-entry.md"
expect "bad entry fails lint" 1 bash "$W" lint "$fx/bad-entry.md"
has "flags heading format" 'heading must be' bash "$W" lint "$fx/bad-entry.md"
has "flags git state" 'git state' bash "$W" lint "$fx/bad-entry.md"
has "flags hard wrap" 'never hard-wrap' bash "$W" lint "$fx/bad-entry.md"
has "flags invented field" "field 'Diagnosis' is not allowed" bash "$W" lint "$fx/bad-entry.md"
has "flags loose bullet" 'top-level bullets must be fields' bash "$W" lint "$fx/bad-entry.md"
has "flags secret" 'possible secret' bash "$W" lint "$fx/bad-entry.md"
has "long bullet warns" 'grew into a paragraph' bash "$W" lint "$fx/long-bullet-entry.md"
expect "long bullet is a warning, not an error" 0 bash "$W" lint "$fx/long-bullet-entry.md"
has "wordy entry warns above the soft threshold" 'longer than most sessions need' bash "$W" lint "$fx/wordy-entry.md"
expect "wordy entry still passes" 0 bash "$W" lint "$fx/wordy-entry.md"
expect "wordy entry fails under a low ceiling" 1 env WORKLOG_MAX_WORDS=100 bash "$W" lint "$fx/wordy-entry.md"
out="$(bash "$W" lint "$fx/good-entry.md")"; printf '%s\n' "$out" | grep -Eq '[0-9]+ ?words|/[0-9]+' && bad "clean lint prints no length" || ok "clean lint prints no length"
out="$(bash "$W" context)"; printf '%s\n' "$out" | grep -Eqi '[0-9]+ words' && bad "context shows no word limit" || ok "context shows no word limit"
has "newest prints top entry" 'Invoice export to CSV' bash "$W" newest
has "hook prints newest entry" 'resume pointer' bash "$W" hook
expect "hook silent without worklog" 0 env CLAUDE_PROJECT_DIR=/nonexistent bash "$W" hook
expect "check passes on committed file" 0 bash "$W" check
has "check reports legacy heading" '1 heading\(s\) predate' bash "$W" check

expect "insert refuses bad draft" 2 bash "$W" insert "$fx/bad-entry.md"
expect "insert good draft" 0 bash "$W" insert "$fx/good-entry.md"
has "new entry is on top" '^## 2026-03-05 \(09:10\)' awk '/^## /{print; exit}' "$repo/WORKLOG.md"
[ "$(grep -c '^## ' "$repo/WORKLOG.md")" = 4 ] && ok "entry count is 4" || bad "entry count is 4"
expect "append-only OK after insert" 0 bash "$W" check

sed -i.bak 's/Skeleton app runs locally/Skeleton app runs/' "$repo/WORKLOG.md" && rm -f "$repo/WORKLOG.md.bak"
expect "append-only guard catches edit to old entry" 1 bash "$W" check
git -C "$repo" checkout -q -- WORKLOG.md

expect "archive keeping 1" 0 bash "$W" archive 1
[ "$(grep -c '^## ' "$repo/WORKLOG.md")" = 1 ] && ok "worklog keeps 1 entry" || bad "worklog keeps 1 entry"
[ "$(grep -c '^## ' "$repo/docs/worklog-archive.md")" = 2 ] && ok "archive holds 2 entries" || bad "archive holds 2 entries"
has "archive is newest first" '^## 2026-03-02' awk '/^## /{print; exit}' "$repo/docs/worklog-archive.md"
grep -q '<!--' "$repo/WORKLOG.md" && ok "header survives archive" || bad "header survives archive"

echo; echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
