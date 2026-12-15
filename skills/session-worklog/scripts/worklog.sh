#!/usr/bin/env bash
# Helper for the session-worklog skill. Everything mechanical lives here (timestamps, placement, linting, archiving) so the model only supplies judgement and the file cannot drift the way hand-edited worklogs do.
set -euo pipefail

# Length limits stay in this script and are printed only when crossed: a number the drafting model can see becomes a target it writes up to.
MAX_WORDS="${WORKLOG_MAX_WORDS:-512}"
WARN_WORDS="${WORKLOG_WARN_WORDS:-150}"
BULLET_WORDS="${WORKLOG_BULLET_WORDS:-60}"
ARCHIVE_KB="${WORKLOG_ARCHIVE_KB:-40}"
ARCHIVE_ENTRIES="${WORKLOG_ARCHIVE_ENTRIES:-30}"
FIELDS='Context|Done|Decisions|Dead ends|Next|Blockers'
HEADING_RE='^## [0-9]{4}-[0-9]{2}-[0-9]{2} \([0-9]{2}:[0-9]{2}(, [A-Za-z]{1,4})?\) — .+'

usage() {
  cat <<'EOF'
Usage: worklog.sh <command> [args]

  stamp                 Print the heading timestamp from the host clock: YYYY-MM-DD (HH:MM)
  newest [FILE]         Print the newest entry and how many commits landed since it
  context [FILE]        Everything needed to draft an entry: rules, newest entry, timestamp, commits since, uncommitted changes
  hook                  SessionStart hook output (silent when the project has no WORKLOG.md)
  lint DRAFT            Check a draft entry; exits 1 on errors
  insert DRAFT [FILE]   Lint the draft, put it above the newest entry, verify nothing else changed
  check [FILE]          Whole-file health: ordering, legacy headings, size, append-only guard
  archive KEEP [FILE]   Keep the newest KEEP entries; move the rest to docs/worklog-archive.md

FILE defaults to WORKLOG.md at $CLAUDE_PROJECT_DIR, else the git root, else the current directory.
Tunables (environment): WORKLOG_MAX_WORDS, WORKLOG_WARN_WORDS, WORKLOG_BULLET_WORDS, WORKLOG_ARCHIVE_KB, WORKLOG_ARCHIVE_ENTRIES.
EOF
}

die() { echo "error: $*" >&2; exit 2; }

worklog_path() {
  if [ -n "${1:-}" ]; then printf '%s\n' "$1"; return; fi
  local root="${CLAUDE_PROJECT_DIR:-}"
  [ -n "$root" ] || root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  printf '%s/WORKLOG.md\n' "$root"
}

file_dir() { (cd "$(dirname "$1")" && pwd); }
in_git() { git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; }

# Entry boundaries are lines starting with "## "; the header (title + rules comment) is everything above the first one.
header_part() { awk '/^## /{exit} {print}' "$1"; }
newest_entry() { awk '/^## /{n++} n==1' "$1" | trim_blank; }
from_entry() { awk -v k="$2" '/^## /{n++} n>=k' "$1"; }
count_entries() { grep -c '^## ' "$1" 2>/dev/null || true; }

trim_blank() {
  awk '{a[NR]=$0} END{s=1; while (s<=NR && a[s] ~ /^[[:space:]]*$/) s++; e=NR; while (e>=s && a[e] ~ /^[[:space:]]*$/) e--; for (i=s; i<=e; i++) print a[i]}'
}

stamp() { date '+%Y-%m-%d (%H:%M)'; }

# "YYYY-MM-DD HH:MM" from the newest heading, or just the date for legacy headings without a time.
newest_since() {
  local h d t
  h="$(awk '/^## /{print; exit}' "$1")"
  d="$(printf '%s\n' "$h" | grep -Eo '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -n1 || true)"
  t="$(printf '%s\n' "$h" | grep -Eo '\([0-9]{2}:[0-9]{2}' | head -n1 | tr -d '(' || true)"
  [ -n "$d" ] && printf '%s%s\n' "$d" "${t:+ $t}"
  return 0
}

commits_since() {
  local f="$1" dir since
  dir="$(file_dir "$f")"
  in_git "$dir" || return 0
  since="$(newest_since "$f")"
  [ -n "$since" ] || return 0
  git -C "$dir" log --since="$since" --format='%h %ad %s' --date=format:'%Y-%m-%d %H:%M' 2>/dev/null || true
}

cmd_newest() {
  local f n
  f="$(worklog_path "${1:-}")"
  [ -f "$f" ] || die "no worklog at $f (run the skill's init mode to create one)"
  newest_entry "$f"
  n="$(commits_since "$f" | grep -c . || true)"
  printf '\n[%s commit(s) since this entry was written, including the commit that recorded it]\n' "$n"
}

cmd_context() {
  local f dir
  f="$(worklog_path "${1:-}")"
  [ -f "$f" ] || die "no worklog at $f (run the skill's init mode to create one)"
  dir="$(file_dir "$f")"
  echo "=== Rules (WORKLOG.md header) ==="
  header_part "$f" | trim_blank
  echo
  echo "=== Newest entry ==="
  newest_entry "$f"
  echo
  echo "=== Heading timestamp to use ==="
  stamp
  echo
  echo "=== Commits since the newest entry (input only; never copy git state into the entry) ==="
  commits_since "$f" | head -n 40
  if in_git "$dir"; then
    echo
    echo "=== Uncommitted changes (input only) ==="
    git -C "$dir" status --short 2>/dev/null | head -n 40 || true
  fi
}

cmd_hook() {
  set +e
  local f n
  f="$(worklog_path "")"
  [ -f "$f" ] || exit 0
  n="$(commits_since "$f" | grep -c .)"
  echo "Session worklog: this project keeps WORKLOG.md (rules in its header comment). Its newest entry is below; **Next** is the resume pointer. Every claim in it was true when written, so re-check any state it mentions before acting on it. Use the session-worklog skill when the user asks to log the session."
  echo
  newest_entry "$f"
  echo
  echo "[${n:-0} commit(s) since this entry was written, including the commit that recorded it]"
  exit 0
}

# Patterns are deliberately conservative: a lint error must be worth fixing, so fuzzy matches (personal data, ticket lists) are warnings only.
GIT_STATE_RE='\b(un)?pushed\b|\buncommitted\b|\bnothing to commit\b|\b(working (tree|copy)|tree|branch|repo|checkout)( is)? clean\b|\b(ahead|behind)( of [^ ]+)?( by)? [0-9]+( commits?)?\b|\b(in sync|up[- ]to[- ]date) with (origin|remote|upstream)\b|\bmerged (in)?to (main|master|trunk|develop)\b|\bat `?[0-9a-f]{7,40}`?([.,;)]|$| )'
GIT_STATE_OK_RE='pushed (back|for|on|through)'
SECRET_RE='AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(password|passwd|pwd|secret|token|api[_-]?key|client[_-]?secret)\b[[:space:]]*[:=][[:space:]]*[^[:space:]`]{6,}|gh[pousr]_[A-Za-z0-9]{30,}|glpat-[A-Za-z0-9_-]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9_-]{20,}'
EMAIL_RE='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
PHONE_RE='\+[0-9]{1,3}[ -]?[0-9]{2,4}[ -]?[0-9]{3}[ -]?[0-9]{3,4}|\b0[0-9]{2}[ -][0-9]{3}[ -][0-9]{4}\b'
IDNUM_RE='\b[0-9]{13}\b'
MONEY_RE='(^|[^A-Za-z])(R|\$|€|£|ZAR|USD|EUR|GBP) ?[0-9][0-9 ,.]*[0-9]'
TICKET_RE='(^|[^A-Za-z0-9&/])#[0-9]+|![0-9]+|\b[A-Z][A-Z0-9]+-[0-9]+\b'

cmd_lint() {
  local f="${1:-}" errors=0 warnings=0 body heading words n
  [ -n "$f" ] || die "lint needs a draft file"
  [ -f "$f" ] || die "no such draft: $f"
  err() { echo "ERROR: $*"; errors=$((errors+1)); }
  warn() { echo "warn:  $*"; warnings=$((warnings+1)); }

  n="$(count_entries "$f")"
  [ "$n" = "1" ] || err "a draft holds exactly one entry (one '## ' heading); found $n"
  heading="$(grep -m1 '^## ' "$f" || true)"
  if [ -n "$heading" ] && ! printf '%s\n' "$heading" | grep -Eq "$HEADING_RE"; then
    err "heading must be '## YYYY-MM-DD (HH:MM) — focus' (optionally '(HH:MM, AB)'); take the time from 'worklog.sh stamp'. Got: $heading"
  fi
  body="$(grep -v '^## ' "$f" || true)"

  local field seen_fields=""
  while IFS= read -r field; do
    [ -n "$field" ] || continue
    if printf '%s\n' "$field" | grep -Eqx "($FIELDS)"; then
      seen_fields="$seen_fields|$field"
    else
      err "field '$field' is not allowed; use only: ${FIELDS//|/, }"
    fi
  done < <(printf '%s\n' "$body" | grep -E '^- \*\*[^*]+:\*\*' | sed -E 's/^- \*\*([^*]+):\*\*.*/\1/')
  case "$seen_fields|" in *"|Done|"*) ;; *) err "missing **Done:**" ;; esac
  case "$seen_fields|" in *"|Next|"*) ;; *) err "missing **Next:** (it is the resume pointer)" ;; esac
  local order expected
  order="$(printf '%s' "$seen_fields" | sed 's/^|//')"
  expected="$(printf '%s\n' Context Done Decisions 'Dead ends' Next Blockers | grep -Fx -f <(printf '%s\n' "$order" | tr '|' '\n') | paste -sd'|' - || true)"
  [ -z "$order" ] || [ "$order" = "$expected" ] || warn "fields out of order (expected ${FIELDS//|/, }); got ${order//|/, }"

  local shape; shape="$(mktemp)"
  printf '%s\n' "$body" | awk '
    /^[[:space:]]*```/ { fence = !fence; next }
    fence || /^[[:space:]]*$/ { next }
    /^- \*\*[^*]+:\*\*/ { next }
    /^- / { print "ERROR: line \"" substr($0, 1, 60) "\": top-level bullets must be fields; nest detail under a field"; next }
    /^[[:space:]]+([-*+]|[0-9]+[.)]) / { next }
    { print "ERROR: line \"" substr($0, 1, 60) "\" continues the previous line: write one line per bullet, never hard-wrap" }
  ' > "$shape" || true
  if [ -s "$shape" ]; then
    cat "$shape"
    errors=$((errors + $(wc -l < "$shape")))
  fi
  rm -f "$shape"

  words="$(printf '%s\n' "$body" | wc -w | tr -d ' ')"
  if [ "$words" -gt "$MAX_WORDS" ]; then
    err "$words words, over the hard ceiling of $MAX_WORDS. Cut activity, keep outcomes and the why"
  elif [ "$words" -gt "$WARN_WORDS" ]; then
    warn "$words words; longer than most sessions need. Delete every sentence the next session wouldn't miss"
  fi
  shape="$(mktemp)"
  printf '%s\n' "$body" | awk -v max="$BULLET_WORDS" '
    /^[[:space:]]*```/ { fence = !fence; next }
    fence || /^[[:space:]]*$/ { next }
    NF > max { print "warn:  bullet \"" substr($0, 1, 50) "...\" has " NF " words: a bullet that grew into a paragraph; split it or cut it" }
  ' > "$shape" || true
  if [ -s "$shape" ]; then
    cat "$shape"
    warnings=$((warnings + $(wc -l < "$shape")))
  fi
  rm -f "$shape"

  local hits
  hits="$(printf '%s\n' "$body" | grep -Eion "$GIT_STATE_RE" | grep -Eiv "$GIT_STATE_OK_RE" || true)"
  [ -z "$hits" ] || err "git state/events do not belong in the worklog (git is authoritative): $(printf '%s' "$hits" | tr '\n' ' ')"
  hits="$(printf '%s\n' "$body" | grep -Eon "$SECRET_RE" | cut -c1-24 || true)"
  [ -z "$hits" ] || err "possible secret or credential (line:match): $(printf '%s' "$hits" | tr '\n' ' ')"
  hits="$(printf '%s\n' "$body" | grep -Eon "$EMAIL_RE|$PHONE_RE|$IDNUM_RE" || true)"
  [ -z "$hits" ] || warn "possible personal data (email/phone/ID number): $(printf '%s' "$hits" | tr '\n' ' ')"
  hits="$(printf '%s\n' "$body" | grep -Eon "$MONEY_RE" || true)"
  [ -z "$hits" ] || warn "money amount; fine for prices or budgets, not for what a named person owes: $(printf '%s' "$hits" | tr '\n' ' ')"
  n="$(printf '%s\n' "$body" | grep -Eo "$TICKET_RE" | wc -l | tr -d ' ' || true)"
  [ "$n" -le 6 ] || warn "$n ticket references; this looks like a ticket-by-ticket list. Link the tracker, don't restate it"
  n="$(printf '%s\n' "$body" | grep -Eo '[0-9a-f]{7,40}' | grep -c '[a-f]' || true)"
  [ "$n" -le 6 ] || warn "$n commit hashes; cite the one or two a decision is about, not every commit"

  echo "lint: $errors error(s), $warnings warning(s)"
  [ "$errors" -eq 0 ]
}

# Older entries (2nd onward in the last commit) must reappear byte-for-byte at the bottom of the working file. The newest committed entry is exempt because it may be amended in the session that wrote it.
append_only_guard() {
  local f="$1" dir base committed current heading
  dir="$(file_dir "$f")"; base="$(basename "$f")"
  if ! in_git "$dir" || ! git -C "$dir" cat-file -e "HEAD:./$base" 2>/dev/null; then
    echo "append-only: no committed version to compare against, skipped"; return 0
  fi
  committed="$(git -C "$dir" show "HEAD:./$base" | awk '/^## /{n++} n>=2')"
  if [ -z "$committed" ]; then echo "append-only: OK (fewer than two committed entries)"; return 0; fi
  heading="$(printf '%s\n' "$committed" | head -n1)"
  current="$(awk -v h="$heading" '$0==h{on=1} on' "$f")"
  if [ "$current" = "$committed" ]; then
    echo "append-only: OK (older entries unchanged since the last commit)"
  else
    echo "APPEND-ONLY VIOLATION: entries below the newest differ from the last commit. Expected only if you just archived; otherwise restore them (git diff -- $base) and put corrections in a new entry."
    return 1
  fi
}

cmd_check() {
  local f entries bytes legacy status=0
  f="$(worklog_path "${1:-}")"
  [ -f "$f" ] || die "no worklog at $f"
  entries="$(count_entries "$f")"; bytes="$(wc -c < "$f" | tr -d ' ')"
  echo "$f: $entries entries, $((bytes / 1024)) KB"
  header_part "$f" | grep -q '<!--' || echo "warn: no rules comment in the header; the skill's init mode adds one"
  legacy="$(grep '^## ' "$f" | grep -Evc "$HEADING_RE" || true)"
  [ "$legacy" = "0" ] || echo "info: $legacy heading(s) predate the current format; leave them as they are (append-only)"
  awk '/^## /{ if (match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) { d = substr($0, RSTART, 10); if (prev != "" && d > prev) printf "warn: line %d dated %s sits below an entry dated %s; newest must be first\n", NR, d, prev; prev = d } }' "$f"
  if [ "$bytes" -gt $((ARCHIVE_KB * 1024)) ] || [ "$entries" -gt "$ARCHIVE_ENTRIES" ]; then
    echo "ARCHIVE SUGGESTED: over ${ARCHIVE_KB} KB or ${ARCHIVE_ENTRIES} entries. Pick the last closed milestone and run: worklog.sh archive <entries-to-keep>"
  fi
  append_only_guard "$f" || status=1
  return "$status"
}

cmd_insert() {
  local draft="${1:-}" f before after tmp clean
  [ -n "$draft" ] || die "insert needs a draft file"
  f="$(worklog_path "${2:-}")"
  [ -f "$f" ] || die "no worklog at $f (run the skill's init mode first)"
  if ! cmd_lint "$draft" >/dev/null; then cmd_lint "$draft" || true; die "draft fails lint; fix it and run insert again"; fi
  before="$(count_entries "$f")"
  clean="$(mktemp)"; tmp="$(mktemp)"
  trim_blank < "$draft" > "$clean"
  awk -v draft="$clean" '
    !done && /^## / { while ((getline line < draft) > 0) print line; print ""; done = 1 }
    { print }
    END { if (!done) { print ""; while ((getline line < draft) > 0) print line } }
  ' "$f" > "$tmp"
  after="$(count_entries "$tmp")"
  if [ "$after" -ne $((before + 1)) ] || [ "$(from_entry "$tmp" 2)" != "$(from_entry "$f" 1)" ]; then
    rm -f "$clean" "$tmp"; die "insert verification failed; WORKLOG.md left unchanged"
  fi
  cat "$tmp" > "$f"
  rm -f "$clean" "$tmp"
  echo "inserted: $(grep -m1 '^## ' "$f")"
  echo "$f now has $after entries"
}

cmd_archive() {
  local keep="${1:-}" f root arch total moved kept old_arch_entries
  printf '%s' "$keep" | grep -Eq '^[1-9][0-9]*$' || die "archive needs the number of newest entries to keep (>= 1)"
  f="$(worklog_path "${2:-}")"
  [ -f "$f" ] || die "no worklog at $f"
  total="$(count_entries "$f")"
  [ "$total" -gt "$keep" ] || { echo "nothing to archive: $total entries, keeping $keep"; return 0; }
  root="$(file_dir "$f")"; arch="$root/docs/worklog-archive.md"
  mkdir -p "$root/docs"
  [ -f "$arch" ] || printf '# Worklog archive\n\nEntries moved out of WORKLOG.md when a milestone closed: unchanged, newest first.\n\n' > "$arch"
  old_arch_entries="$(count_entries "$arch")"
  moved="$(mktemp)"; kept="$(mktemp)"
  awk -v k="$keep" '/^## /{n++} n>k' "$f" | trim_blank > "$moved"
  awk -v k="$keep" '/^## /{n++} n<=k' "$f" | trim_blank > "$kept"
  {
    header_part "$arch" | trim_blank; echo
    cat "$moved"
    if [ "$old_arch_entries" -gt 0 ]; then echo; from_entry "$arch" 1 | trim_blank; fi
  } > "$arch.new"
  cat "$arch.new" > "$arch"; rm -f "$arch.new"
  cat "$kept" > "$f"
  echo "archived $((total - keep)) entries to docs/worklog-archive.md ($(count_entries "$arch") there now); WORKLOG.md keeps $(count_entries "$f")"
  rm -f "$moved" "$kept"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  stamp) stamp ;;
  newest) cmd_newest "$@" ;;
  context) cmd_context "$@" ;;
  hook) cmd_hook ;;
  lint) cmd_lint "$@" ;;
  insert) cmd_insert "$@" ;;
  check) cmd_check "$@" ;;
  archive) cmd_archive "$@" ;;
  -h|--help|help|"") usage ;;
  *) usage >&2; exit 2 ;;
esac
