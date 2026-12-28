# Independent verifier · B5-API-FLUTTER-11679

This directory is the evaluator-only harness. Do not ship it with the starter
app.

## Design

- `tests/verifier_acceptance_test.dart` contains **16 hidden acceptance tests**.
- `tests/support/hidden_ferry_transport.dart` is an independent in-memory
  `FerryTransport` double. It implements the published contract with different
  synthetic sailings (`HID-FL-11679-...`), bookings (`HID-BKG-11679-...`), ticket
  codes and versions, plus deterministic fault injection (503, 429 with
  `Retry-After`, lost-success response, `sailing_changed`, `hold_expired`,
  validation errors, 401, version conflicts and gated response order).
- Hidden tests import only the public barrel
  `package:qinglan_ferry/ferry_app.dart`, instantiate the public
  `HttpFerryApi(transport: ...)`, `QinglanFerryApp(api: ...)`,
  `BookingCoordinator` and `MemoryBookingJournal`, and drive documented keys.
  They do not import reference coordinator helpers, the local mock server or
  visible test support.
- Networking is intercepted through the public `FerryTransport` seam, so the
  real `HttpFerryApi` path/query/header/body serialization and error mapping are
  exercised. This is independent of the local mock server implementation.
- The runner assembles each candidate from its `lib/`, `pubspec.yaml` and
  `pubspec.lock` plus this hidden test directory. Candidate-visible tests are
  not copied or run, so a candidate cannot weaken them. The rendered matrix is
  written to JSON.
- `real_api_smoke.dart` separately starts the real pure-Dart local mock server,
  drives the reference app's real `dart:io` `HttpFerryTransport` through a full
  hold → confirm → cancel flow, and closes it. This is a regression check for
  the network path outside the fake transport.

## Covered hidden behavior

| Area | Hidden test |
|---|---|
| API wire contract and request headers | `hidden: API client sends key, cursor, body and write headers` |
| Page merge/de-duplication | `hidden: sailing pages merge and de-duplicate` |
| Stale page after refresh | `hidden: stale page is ignored after refresh` |
| Hold/confirm idempotency keys | `hidden: hold and confirm use distinct idempotency keys` |
| Retry budget and key reuse | `hidden: transient hold failures stop after three attempts` |
| 429 `Retry-After` | `hidden: 429 waits for Retry-After before retry` |
| Lost confirm success response | `hidden: lost confirm response replays without a second booking` |
| Compensation and cleanup | `hidden: definitive confirm failure releases hold and clears journal` |
| Retry exhaustion + journal | `hidden: exhausted confirm retries stay journaled and resume` |
| App restart recovery | `hidden: app restart resumes a journaled confirmation` |
| Expired hold | `hidden: hold expiry clears the journal without a release` |
| Sailing version conflict UI | `hidden: sailing version conflict refreshes the detail` |
| Cancel conditions/status | `hidden: cancel uses If-Match and updates the booking status` |
| Cancel 409 UI | `hidden: cancel version conflict is shown without blind retry` |
| 401 handling | `hidden: 401 is surfaced once without a retry loop` |
| Booking pagination | `hidden: bookings paginate and expose older tickets` |

## Running

From the package root:

```bash
flutter --version
dart verifier/run.dart --flutter /path/to/flutter/bin/flutter \
  --report verifier-report.json
```

On Windows pass `...\flutter\bin\flutter.bat`. Options are `--flutter`, `--report`,
`--only <name>` and `--keep-work`. The runner needs network/cached access to the
hosted `material_ui` package for `flutter pub get`; test execution itself is
local.

Exit code 0 means the full expected matrix matched. A candidate is "invalid"
if it fails to compile/load or does not execute all 16 hidden tests; invalid is
not counted as a passing negative.

## Expected matrix

Verified with Flutter 3.50.4 / Dart 3.14.4:

| Candidate | Expected | Total | Passed | Failed |
|---|---|---:|---:|---:|
| `starter` | FAIL | 16 | 2 | 14 |
| `reference` | PASS | 16 | 16 | 0 |
| `alt` | PASS | 16 | 16 | 0 |
| `negative-incomplete` | FAIL | 16 | 13 | 3 |
| `negative-hardcoded` | FAIL | 16 | 8 | 8 |

## Scope notes

- The hidden suite does not run the candidate-visible tests and does not use
  `mock_api` fixture IDs. It does not use sockets; the separate real smoke does.
- The app has Android/iOS scaffolding only. No device/emulator, platform build,
  Web build, screenshot, accessibility audit or numeric performance budget is
  part of this package.
- Fault injection is deterministic and synchronous from the test's perspective;
  `RetryPolicy`/`sleep` are public injection points so tests can assert delays
  without waiting.
- The verifier is for correctness and regression of API semantics, UI state,
  idempotency, compensation, journal recovery and conflict handling. It is not a
  production security/payment or load-test harness.
