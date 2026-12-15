# session-worklog

Low-ceremony session tracking for AI-assisted coding. Each repo has one file, `WORKLOG.md`, with one short entry per working session, newest first. At the start of a session the agent reads the newest entry and picks up from its **Next**. At the end you say **"log this session"**: the agent drafts the entry, you review it, and it goes into the session's closing commit.

This is a [Claude Code](https://code.claude.com) plugin and an [Agent Skill](https://agentskills.io). The skill works in any agent that reads `SKILL.md`. The plugin adds a hook that loads the newest entry automatically.

## What an entry looks like

```markdown
## 2026-03-04 (16:20) — Invoice export to CSV

- **Done:** CSV export of invoices works end to end for single-currency accounts (#41); the download button is behind the `export` flag.
- **Decisions:** Rows are streamed from a cursor instead of building the file in memory; the first attempt hit the 2 GB memory limit on a 50k-invoice account.
- **Dead ends:** The ORM's batch iterator still loads relations eagerly, so it was dropped for a plain query.
- **Next:**
  1. Agree the multi-currency column layout with finance: one amount column plus a currency column, or one column per currency.
  2. Remove the `export` flag once #41's acceptance test passes in staging.
```

The fields are **Done**, **Decisions** and **Next**, plus **Blockers**, **Dead ends** and **Context** when they apply. Most entries need only a few lines; the linter's ceiling is 512 words.

## Install

**Claude Code plugin (recommended).** This installs the skill and a `SessionStart` hook. The hook prints the newest entry into context when a session starts, resumes, or restarts after `/clear` or compaction.

```bash
claude plugin marketplace add GeraldScott/session-worklog
claude plugin install session-worklog@session-worklog
```

**Skill only, for Claude Code or other agents.** Install it with [`npx skills`](https://skills.sh):

```bash
npx skills add GeraldScott/session-worklog
```

**Manual.** Copy `skills/session-worklog/` into `~/.claude/skills/`, or into a project's `.claude/skills/`.

Without the plugin's hook, session start depends on the line in `CLAUDE.md` that the skill's init mode adds.

## Use

| Say | What happens |
|---|---|
| "set up a session worklog" | Creates `WORKLOG.md` with the rules in its header comment and a truthful first **Next**, and adds a short pointer to `CLAUDE.md` or `AGENTS.md`. |
| "where were we" / session start | Reads the newest entry, says where things stand, and re-checks any state the entry mentions before acting on it. |
| "log this session" | Gathers the commits since the last entry, drafts the new entry, lints it, shows it to you for review, then inserts it at the top. |
| "archive the worklog" | Moves entries older than a milestone you choose to `docs/worklog-archive.md`, unchanged. |

The mechanical steps are done by `skills/session-worklog/scripts/worklog.sh`, a dependency-free Bash script that runs on Linux, macOS and Git Bash. The model supplies only the judgement.

- **Timestamps** come from the host clock, never a guess.
- **`insert`** places the new entry at the top and verifies that nothing else in the file changed.
- **`lint`** rejects:
  - wrong heading formats;
  - fields outside the allowed set;
  - hard-wrapped lines;
  - entries over a hard word ceiling meant only for runaways;
  - git state ("pushed", "working tree clean", "ahead 3");
  - likely secrets.

  It also warns about entries longer than most sessions need, bullets that have grown into paragraphs, likely personal data, and ticket-by-ticket lists. It prints a length only when a limit is crossed, so the drafting agent never sees a number to write up to.
- **`check`** reports:
  - entries out of order;
  - the file's size, with a suggestion to archive when it has grown;
  - any edit to older entries since the last commit (the append-only guard).

You can adjust the limits with environment variables:

| Variable | Default | Effect |
|---|---|---|
| `WORKLOG_WARN_WORDS` | 150 | Warn above this many words per entry |
| `WORKLOG_MAX_WORDS` | 512 | Reject entries above this many words |
| `WORKLOG_BULLET_WORDS` | 60 | Warn about any single bullet longer than this |
| `WORKLOG_ARCHIVE_KB` | 40 | Suggest archiving above this file size |
| `WORKLOG_ARCHIVE_ENTRIES` | 30 | Suggest archiving above this many entries |

## The rules

1. **Append-only.** Old entries are never rewritten or deleted. You can amend the newest entry, but only in the session that wrote it.
2. **Human-curated.** The agent drafts and you review. An agent left to write its own memory unsupervised does worse than one working from human-curated context.
3. **Newest first.** The most common question is "what happened last time, and what's next?", so the answer should be visible without scrolling.
4. **No duplicated machine state.** Issue trackers, ADRs and git are authoritative. The worklog is the narrative on top of them: the why, the judgement calls, and the dead ends.
5. **Archive by milestone.** A worklog too big to read in one pass fails, and an agent pays for every line it loads into context.

## Why this shape

Four traditions converge on this format:

| Tradition | What it contributes |
|---|---|
| The engineering daybook (*The Pragmatic Programmer*) | Append-only and dated; the payoff is recall months later. |
| [Keep a Changelog](https://keepachangelog.com) | Newest first; recording as you go beats reconstructing at the end. |
| The standup triad | Done / Next / Blockers is the minimum useful session summary. |
| [Anthropic's long-running agent harness](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents) | Read the progress log at the start of every session and update it at the end; assume you will be interrupted. |

A single file beats one file per session. It is easier to grep, it has one git history, and adding to it takes no setup. Friction is what kills habits like this one.

### What five months of real use changed

Before this was packaged as a skill, it ran by hand-written instructions across 11 repositories, producing 434 entries from July to December 2026. Several failure modes kept recurring, and the skill now prevents them mechanically:

- **Entries ran long.** They averaged about 300 words against a 6–10 line target, and a few passed 1,000. Line counts didn't hold them back, because a single bullet grew into a paragraph. The linter now enforces a word ceiling (512 by default) that catches the runaways, and the rules ask for far fewer words.
- **Nothing was ever archived.** Three files grew past 170 KB, too big for an agent to read in one pass. `check` now suggests archiving.
- **Heading formats drifted:** `(am)`, `(pm)`, a missing time, date ranges, and sessions after midnight filed under the wrong date. The timestamp now comes from the host clock.
- **Older entries were rewritten after the fact.** The append-only guard now catches this.
- **Git state crept in** ("pushed, clean", "uncommitted at draft"), and tracker content was restated ticket by ticket. The linter now flags both.
- **Fields multiplied** ("Diagnosis", "Verified state", "Ops note"). The set is now fixed. The extras worth keeping, **Dead ends** and **Context**, became optional fields.

What worked, and is kept:
- the rules live in the worklog's own header comment, with a one-line pointer in `CLAUDE.md`;
- **Next** is written as numbered steps;
- **Decisions** name the rejected alternative and give the reason.

## Related work

- **[`handoff`](https://github.com/mattpocock/skills) by Matt Pocock** writes a one-off handoff to a temporary directory, for a fresh agent to pick up partway through a task. It complements this skill rather than competing with it: you hand off when the context window fills up, and you log at the session boundary. This skill borrows its "true when written, re-check before acting" warning.
- **[Cline Memory Bank](https://docs.cline.bot/features/memory-bank)** keeps several context files with a "current state" file that gets overwritten. Here the newest entry plays that role, and the history stays immutable.

## Development

```bash
bash tests/run.sh                        # script tests against synthetic fixtures
claude plugin validate .                 # plugin and marketplace manifests
```

## License

[MIT](LICENSE)
