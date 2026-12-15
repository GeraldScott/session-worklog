## 2026-03-05 (09:10) — Multi-currency export layout

- **Done:** Multi-currency accounts export one amount column plus a currency column (#43).
- **Decisions:** One column per currency was rejected; finance pivots in a spreadsheet anyway and wide files broke their import macro.
- **Next:**
  1. Remove the `export` flag once #41's acceptance test passes in staging.
