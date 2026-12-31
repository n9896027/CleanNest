---
name: cleannest-autopilot
description: Run safe Mac cleanup and undo via CleanNestMCP tokenized tools. Use when asked to auto-operate CleanNest or free disk space.
---

# CleanNest Autopilot

Never run `rm -rf`, `kill -9`, or raw path deletion. Use only `CleanNestMCP` tokenized tools:

1. Call `cleannest.pro_discover_candidates` (`fresh: true`) for locks, idle days, and model/project clues.
2. Combine evidence with active projects; write a `rationale` (10-280 chars) per action. Protect needed items via `cleannest.pro_manage_preferences`.
3. Call `cleannest.pro_submit_plan` with returned `candidate_token` values. Use `defer_until_unlocked` when locked.
4. Report reclaimed bytes, deferred items, GUI approvals, and `transaction_id` for `cleannest.pro_undo_transaction`.
