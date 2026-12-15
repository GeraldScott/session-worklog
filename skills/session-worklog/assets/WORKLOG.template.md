# Worklog — {{PROJECT}}

<!--
Session worklog rules. This comment is the single source of truth; CLAUDE.md only points here.
- One entry per working session, newest first. Position is the order; never reorder entries.
- Append-only: once a later entry exists, an entry is never edited or deleted. The newest entry may be amended only in the session that wrote it; later corrections go in a new entry.
- Heading: `## YYYY-MM-DD (HH:MM) — <one-line session focus>`, 24-hour time from the host clock when the entry is written. Projects with several developers add initials: `(HH:MM, AB)`.
- Fields, in this order, and no others:
  - **Context** (optional): for projects without a tracker, the in-flight branch, PR or plan, why it exists and what is left on it; never its sync state.
  - **Done**: outcomes, not activity.
  - **Decisions**: what was chosen, the alternative that was rejected, and why. Durable ones are also promoted to {{DECISION_LOG}}.
  - **Dead ends** (optional): approaches tried and abandoned, so nobody retries them.
  - **Next**: numbered steps a cold reader could start on. This is the resume pointer.
  - **Blockers** (optional): only when real.
- As short as it can be while a cold reader can still resume from Next; a short session gets a short entry. One line per bullet; never hard-wrap.
- State lives in {{TRACKER}}. Link to it (issue ids, paths, URLs); never restate it, and no ticket-by-ticket lists.
- No git state or events (pushed, clean, merged, ahead N, "at <hash>"): git answers those. A hash is fine as a citation of what a decision was about.
- No secrets, credentials or personal data: this file is committed and lives forever.
- When a milestone closes, or the file passes about 40 KB, move older entries to docs/worklog-archive.md.
-->

## {{STAMP}} — Adopted session worklog

- **Done:** Adopted the session-worklog method for this project.
- **Next:** {{NEXT}}
