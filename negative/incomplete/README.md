# Negative control: non-durable operation

This is intentionally incomplete and is not a valid answer.

It implements headers, retries, lost-response replay, page merging/stale guard,
hold compensation and cancellation, but its `BookingCoordinator` never writes
`PendingReservation` and always returns `null` from `resumePending`. The pending
operation is therefore lost after ambiguous failures and process restarts.

Expected results:

- **Visible tests:** 13 tests, **12 passed, 1 failed** — the visible recovery test
  (`exhausted retries stay journaled and resume without re-holding`).
- **Hidden tests:** 16 tests, **13 passed, 3 failed**:
  - `hidden: transient hold failures stop after three attempts`
  - `hidden: exhausted confirm retries stay journaled and resume`
  - `hidden: app restart resumes a journaled confirmation`

All other hidden checks, including the API contract, 429/503 retry behavior,
lost response, 410/422 handling and cancellation conflict, pass. It must not be
used as a reference answer.
