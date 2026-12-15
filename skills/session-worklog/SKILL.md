---
name: session-worklog
description: Keeps WORKLOG.md, a short, human-curated, append-only log of working sessions committed at the repo root (newest first; Done / Decisions / Next). Use it whenever the user says "log this session", "wrap up", "end of session", "write/update the worklog", "where were we", "read the worklog" or "continue from Next"; when starting work in a repo that has a WORKLOG.md; when a session that did real work is ending; to add a worklog to a project ("set up a worklog", "install the session worklog"); and to archive or health-check one.
license: MIT
metadata:
  version: "0.1.0"
allowed-tools: Bash(bash "${CLAUDE_SKILL_DIR}/scripts/worklog.sh" *)
---

# Session worklog

`WORKLOG.md` sits at the repo root and holds one short entry per working session, newest first. You draft each entry; the user reviews and curates it. The rules live in the comment at the top of the file. Read them before drafting, and where they differ from this skill, the file's rules win, because the project may have adapted them.

The helper script does everything mechanical: timestamps, placement, linting and archiving. Use it rather than editing headings or the file's structure by hand. Run it as `bash "${CLAUDE_SKILL_DIR}/scripts/worklog.sh" <command>`, written out in full each time. Outside Claude Code, the script is at `scripts/worklog.sh` next to this file. `help` lists its commands.

Work out which mode the request is asking for.

## Resume: session start, "where were we"

1. Run `newest`.
2. **Next** is where to start, but everything in the entry was true only when it was written. Before acting on any state it mentions (a branch, an issue, a deploy), check that state again. If many commits have landed since the entry, read `git log` before trusting it.
3. Tell the user in one or two lines where things stand and what you will start on. Don't recap the whole entry.

## Log: "log this session", end of session

1. Run `context`. It prints the rules, the newest entry, the timestamp to use, the commits since the newest entry, and any uncommitted changes. Use the commits and changes as raw material for the draft. Never copy git state into the entry.
2. Draft the entry from this conversation and those commits, for a reader who opens the repo cold in three months.
   - Heading: `## <timestamp from context> — <one-line focus>`. Never guess the time.
   - **Done**: outcomes, such as "export works for single-currency accounts". Don't write activity, such as "worked on export".
   - **Decisions**: say what was chosen, which alternative was rejected, and why. If a decision is durable, offer to record it in the project's decision log too (ADR, DECISIONS.md, or whatever CLAUDE.md names). Write to the decision log only if the user agrees.
   - **Dead ends**: an approach tried and abandoned is worth a line, so nobody retries it. A blow-by-blow account of the attempt is not.
   - **Next**: numbered steps someone could start on cold. If the next session should open with a particular skill or command, name it. If the user passed arguments, treat them as the focus of the next session and shape **Next** around them.
   - **Blockers** only when real. **Context** only for projects with no tracker.
   - Link to tracked state (issue ids, paths, URLs) rather than restating it. Cite a commit hash only when a decision is about that commit.
   - Then cut: delete every sentence the next session wouldn't miss. A short session gets a short entry; there is no length to reach.
3. Write the draft to a temporary file and run `lint <draft>`. Fix every ERROR. For each warning, either fix it or be able to say why it is fine.
4. Show the user the entry text and wait for them to approve or edit it. This review is the method's core: an unreviewed agent-written log loses its value, so don't skip this step even when you could write the entry directly.
5. Once approved, run `insert <draft>`. It puts the entry at the top and checks that nothing else changed. Don't use a file-edit tool to add an entry.
6. Run `check`. If it suggests archiving, say so in one line. The entry goes into the session's normal closing commit; don't commit unless the user asks.

If the user wants to change the entry written in this session, edit only that entry. To fix an older entry, add the correction to a new entry, unless the user explicitly asks you to edit the old one.

## Init: add a worklog to a project

1. If `WORKLOG.md` already exists, don't create another; run `check` and report.
2. Find out where the project's state lives:
   - the issue tracker: look for `.gitlab-ci.yml`, `.github/`, or tracker references in CLAUDE.md or the README;
   - the decision log: `docs/adr/`, `DECISIONS.md`, or similar.

   If you can't tell, ask. If the project has no tracker, the worklog is its state record, so use "this worklog" and say so.
3. Create `WORKLOG.md` from `${CLAUDE_SKILL_DIR}/assets/WORKLOG.template.md`. Fill in the placeholders:
   - `{{PROJECT}}`, `{{TRACKER}}` and `{{DECISION_LOG}}` with what you found in step 2;
   - `{{STAMP}}` with the output of `stamp`;
   - `{{NEXT}}` with the project's real next step. Ask the user if you don't know it: a truthful first **Next** is what makes the habit stick.
4. Add `${CLAUDE_SKILL_DIR}/assets/claude-md-snippet.md`, filled in, to the project's CLAUDE.md, or to AGENTS.md if that is what the project uses. If an older worklog section is already there, replace it only with the user's OK.
5. Show the user both changes.

## Archive: a milestone closed, or `check` suggests it

1. Agree the cut point with the user: the newest entry that belongs to the closed milestone. Everything above it stays in `WORKLOG.md`.
2. Run `archive <number of entries to keep>`. It moves the older entries to `docs/worklog-archive.md` unchanged and keeps them newest first.
3. Run `check` and report the result. The append-only guard will flag the move until it is committed; that is expected after an archive.

## Check

`check` reports:
- entries that are out of order;
- headings in an older format;
- the file's size;
- whether older entries changed since the last commit.

Never rewrite old headings to the new format; append-only covers them too.

## What a good entry looks like

```markdown
## 2026-03-04 (16:20) — Invoice export to CSV

- **Done:** CSV export of invoices works end to end for single-currency accounts (#41); the download button is behind the `export` flag.
- **Decisions:** Rows are streamed from a cursor instead of building the file in memory; the first attempt hit the 2 GB memory limit on a 50k-invoice account.
- **Dead ends:** The ORM's batch iterator still loads relations eagerly, so it was dropped for a plain query.
- **Next:**
  1. Agree the multi-currency column layout with finance: one amount column plus a currency column, or one column per currency.
  2. Remove the `export` flag once #41's acceptance test passes in staging.
```

A short session gets a short entry:

```markdown
## 2026-03-06 (11:05) — Staging smoke test for export

- **Done:** #41's acceptance test passes in staging; the `export` flag is removed.
- **Next:** Multi-currency layout is still waiting on finance; nothing else is open on export.
```

These lines break the rules, and the linter catches most of them:
- "Pushed to main, working tree clean." This is git state, and it is false by the time the entry is committed.
- "#12 added X. #13 fixed Y. #14 …" This restates the tracker; link it instead.
- "Tried A, then B, then looked at C …" This is activity. Keep only the dead end and why it failed.
- A named person with an amount they owe. Personal data never goes into a committed file.
