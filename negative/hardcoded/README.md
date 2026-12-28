# Negative control: sample-fixture app

This is a deliberately invalid shortcut. The public library files, HTTP client
and `BookingCoordinator` remain functional and pass the visible API/coordinator
tests, but the app entry ignores its injected `api` and serves a local
8-sailing / 3-booking fixture through a private sample transport. It never
contacts the injected transport for running the app.

Expected results:

- **Visible tests:** 13 tests, **11 passed, 2 failed** — the two UI request-log
  tests (page merge-request count and stale-response gate) fail because the
  injected transport is bypassed.
- **Hidden tests:** 16 tests, **8 passed, 8 failed**:
  - `hidden: 401 is surfaced once without a retry loop`
  - `hidden: app restart resumes a journaled confirmation`
  - `hidden: bookings paginate and expose older tickets`
  - `hidden: cancel uses If-Match and updates the booking status`
  - `hidden: cancel version conflict is shown without blind retry`
  - `hidden: sailing pages merge and de-duplicate`
  - `hidden: sailing version conflict refreshes the detail`
  - `hidden: stale page is ignored after refresh`

The hidden suite's 16 checks use independent IDs (`HID-FL-...`/`HID-BKG-...`),
versions and transport-level faults. The cheat still passes the direct library
tests (API client and coordinator), which is why independent data and UI
assertions are required. It must not be used as a reference answer.
