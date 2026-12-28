# B5-API-FLUTTER-11679 · 青岚渡口 · Flutter 移动端接口联调

A complete synthetic B5 “接口联调 · Flutter 移动端 · 困难” benchmark package:
a runnable but intentionally incomplete ferry-ticket counter app, a local pure
Dart HTTP API, a four-round task, two different passing implementations, two
failing negative controls, and an independent hidden verifier that injects
independent IDs and transport-level faults.

- **Task/package id**: `B5-API-FLUTTER-11679`
- **Source listing**: ClawHunt problem `20692` / `#11679` (package only; not uploaded)
- **Stack**: Flutter 3.50.4, Dart 3.14.4, pure `dart:io` HTTP on Android/iOS
- **Difficulty**: hard
- **Scenario**: “青岚渡口”, a synthetic ferry-ticket counter app

The package contains no real customer data, production data, real brands,
payment credentials, personal information or usable API credentials. All
sailings, bookings, ticket codes, times, payment tokens and the synthetic local
API key are fictional.

## Contents

| Path | Purpose |
|---|---|
| `task.md` | Solver-facing task: four user rounds, full API contract, public injection seams, widget keys, initial-workspace notes and acceptance criteria. |
| `app/` | Runnable mobile Flutter starter workspace with Android/iOS scaffolding, broken advanced integration and 13 visible tests. |
| `mock_api/` | Pure-Dart in-memory local API (8 sailings, 3 bookings), CLI server, contract self-check. |
| `solutions/reference/` | Reference implementation: procedural coordinator, retries/backoff, journal, compensation and conflict handling. |
| `solutions/alt/` | Alternative implementation: explicit reservation state machine + retry executor, same public contract. |
| `negative/incomplete/` | Non-durable negative: retries and compensation work, but the pending journal is never written/recovered. |
| `negative/hardcoded/` | Cheat negative: ignores the injected API and serves the visible sample IDs from a local fixture. |
| `verifier/` | 16 hidden acceptance tests with independent data/fault-injecting `FerryTransport`, runner and report matrix. |
| `verification-log.md` | Actual toolchain, runs, counts, real HTTP smoke and honest gaps. |
| `provenance.md`, `uniqueness.md`, `THIRD_PARTY_NOTICES.md`, `LICENSE` | Provenance, originality, third-party notices and MIT license with explicit AI training/evaluation/modification permission. |
| `checksums.txt` | SHA-256 list of package files after the final content freeze. |

## Scenario and interface contract

Staff browse ferry sailings, choose a cabin class and party size, place a seat
hold, confirm a synthetic payment token, and receive a ticket code. A booking
looks like a single tap but is a multi-step API operation:

1. `GET /api/v1/sailings?limit=5&cursor=...` and
   `GET /api/v1/sailings/{id}`; page items merge by id and replay the opaque
   cursor.
2. `POST /api/v1/sailings/{id}/holds` with `Idempotency-Key` and
   `{seatClass, seats, expectedVersion}`.
3. `POST /api/v1/holds/{holdId}/confirm` with a separate `Idempotency-Key` and
   a synthetic payment token.
4. `DELETE /api/v1/holds/{holdId}` to release a hold when confirmation
   definitively fails.
5. `POST /api/v1/bookings/{id}/cancel` with `If-Match: "<version>"` and
   `Idempotency-Key`; a 409 carries the latest booking.
6. `GET /api/v1/bookings?limit=5&cursor=...` for the ticket list.

Transient failures (network/5xx/429) retry a logical write at most three times
with the same idempotency keys; 429 respects `Retry-After`. A lost successful
confirmation must replay idempotently, not create a second ticket. A confirm
failure releases the hold best-effort; retry exhaustion keeps a durable
`PendingReservation` so an app restart can resume with the original hold,
confirm key and payment token. A 410 hold-expired clears the record.

The full request/response fields, error envelope, status codes, UI keys and
public classes are in `task.md`.

## Public injection seams

The verifier does not import reference helper classes or the local mock server.
It injects at the documented public seams:

- `HttpFerryApi(transport: IndependentFerryTransport(apiKey: ...))` — the fake
  records paths, query strings, headers, idempotency keys and bodies, and can
  inject 503, 429, lost confirm responses, 409, 410, 422, 401 and gated delays.
- `QinglanFerryApp(api: ..., journal: ..., retryPolicy: ..., sleep: ...)` — the
  public widget entry.
- `BookingCoordinator(api: ..., journal: ..., retryPolicy: ..., sleep: ...)`
  and `MemoryBookingJournal` — direct orchestration/recovery tests.
- `FerryTransport`, `FerryApi`, `BookingJournal`, `PendingReservation`,
  `RetryPolicy` and the typed exceptions are exported from
  `package:qinglan_ferry/ferry_app.dart`.

The hidden data uses IDs/shapes different from the local mock API, so public
sample IDs and fixture responses cannot satisfy the suite.

## Toolchain and dependencies

Verified on the Windows cloud PC:

```text
Flutter 3.50.4 · channel stable · revision fd84ba6db8
Dart 3.14.4 (stable) · DevTools 2.61.0
Windows 11 cloud PC, 4 cores / 8 GB
China mirrors:
  FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
  PUB_HOSTED_URL=https://pub.flutter-io.cn
```

The Flutter app declares only:

- Flutter SDK
- `material_ui: ^1.14.0` (resolved to 1.14.0 by `app/pubspec.lock`)
- `flutter_test` (SDK)

No third-party HTTP, database, state-management, offline-queue, image, font or
other packages are used. Networking uses `dart:io` `HttpClient`, which is also
why the app is Android/iOS-only here; no Web or desktop build is claimed. The
pure-Dart `mock_api/` has no package dependencies. `pubspec.lock` files pin the
verified resolution.

## Running the initial workspace

```bash
cd mock_api
dart pub get
dart run bin/server.dart --host 127.0.0.1 --port 8788
# another terminal
cd ../app
flutter pub get
flutter test
```

Initial visible-test result: **13 tests, 4 passed, 9 failed**. The four passing
tests cover basic API-key/list shape, sailing detail/tickets, the first app page
and a lenient happy path. The failures are the advanced failures described in
`task.md`: page merging/stale guard, write headers, retries/backoff, lost
responses, compensation, durable recovery and cancel headers.

The initial App deliberately omits `Idempotency-Key`/`If-Match`, so its writes
are rejected by the complete local mock API with 428. The visible test fake is
lenient on that one happy path so the starter still demonstrates its screens.
The mock API's own self-check is:

```bash
cd mock_api
dart run tool/self_check.dart
```

## Hidden verifier

`verifier/tests/verifier_acceptance_test.dart` contains **16 hidden tests**. The
support double `HiddenFerryTransport` has its own sailings (`HID-FL-...`),
bookings (`HID-BKG-...`), ticket codes and fault flags. It implements the public
`FerryTransport` interface, records every request, and injects deterministic
503/429/lost-response/409/410/422/401 and gated stale-response conditions.

The Flutter runner stages each candidate from its `lib/`, `pubspec.yaml` and
`pubspec.lock` plus the hidden test directory, runs `flutter pub get`, executes
the hidden suite, and reports the matrix. It does not copy candidate tests, so a
solver cannot weaken the visible suite to pass.

```bash
# from package root
dart verifier/run.dart --flutter /path/to/flutter/bin/flutter \
  --report verifier-report.json
```

On Windows pass `...\flutter\bin\flutter.bat`. Expected/verified matrix:

| Candidate | Expected | Hidden tests | Passed | Failed |
|---|---|---:|---:|---:|
| `starter` | FAIL | 16 | 2 | 14 |
| `reference` | PASS | 16 | 16 | 0 |
| `alt` | PASS | 16 | 16 | 0 |
| `negative-incomplete` | FAIL | 16 | 13 | 3 |
| `negative-hardcoded` | FAIL | 16 | 8 | 8 |

Visible matrix:

| Package | Visible tests | Passed | Failed |
|---|---:|---:|---:|
| `app/` starter | 13 | 4 | 9 |
| `solutions/reference` | 13 | 13 | 0 |
| `solutions/alt` | 13 | 13 | 0 |
| `negative/incomplete` | 13 | 12 | 1 |
| `negative/hardcoded` | 13 | 11 | 2 |

All five candidates pass `flutter analyze` (no issues). The reference and alt
pass both visible and hidden suites. `negative-incomplete` is rejected because
it does not persist/recover pending work; `negative-hardcoded` is rejected
because its visible fixture cannot satisfy independent hidden IDs or injected
faults, even though all coordinator/API library tests still pass.

## Real-network evidence

The reference's actual `dart:io` HTTP client was run against the real local mock
server (not a mock transport):

```bash
dart run verifier/real_api_smoke.dart
```

Result: `real HTTP smoke passed: BKG-11679-100 -> cancelled`. It covered
sailings, hold, confirm, cancel, the synthetic headers and the mock server's
idempotency/If-Match checks. The mock API's own self-check also passed. No
Android/iOS emulator, device, Xcode, APK/IPA or app-store build was run; no Web
build is claimed because the app's mobile HTTP stack uses `dart:io`. This is
stated as an honest gap in `verification-log.md`.

## Implementation notes

- **Reference**: `BookingCoordinator` uses a straight-line `_continuePending`
  flow with a retry loop, shared `RetryPolicy`, durable `PendingReservation`,
  typed conflict translation and best-effort hold release. `HttpFerryApi`
  handles request headers/body/response mapping and `Retry-After`.
- **Alternative**: a typed `ReservationMachine` that transition-loops between
  `holding` and `confirming`, with a separate `RetryExecutor`; it preserves the
  same public constructor/method/exception/UI contract. The alternative is an
  independent orchestration/retry architecture, not a copy of the reference
  procedure.
- **Negative-incomplete**: retries, headers, pagination and compensation work,
  but `reserve` never writes the pending journal and `resumePending` returns
  null. It loses 3 hidden recovery tests and 1 visible recovery test.
- **Negative-hardcoded**: the public library and visible fake remain functional,
  but `QinglanFerryApp` ignores the injected API and serves a local 8-sailing /
  3-booking fixture. It passes the API/coordinator library tests but fails
  independent UI, restart, conflict, error and pagination checks.

## Boundaries and honest gaps

- Verified: Flutter analyze and visible tests for all five candidates, the
  16-test hidden matrix, the pure-Dart mock API self-check, and a real `dart:io`
  HTTP smoke against that server with the reference client. No real Android/iOS
  device/emulator or platform build was run; no Web/desktop target exists.
- The app repository is in-memory plus a local JSON booking journal; there is no
  database, authentication, payment provider, push, maps, photos or durable OS
  storage abstraction. The booking journal defaults to a system temp directory
  and can be injected with `MemoryBookingJournal` or `FileBookingJournal`.
- No real payment credentials, API credentials, customer data or external
  network access is included. The package contains no screenshot or pixel-level
  visual regression claim; UI acceptance is through public widget keys and
  independent hidden data.
- This is an API-integration task, not a deployment, performance or security
  certification task. There is no numeric latency/memory budget, no real remote
  service, and no background restore across OS process death beyond the
  documented journal-resume behavior.
- A real full-stack production app would need payment, account, server
  persistence, TLS and release/signing work; those are explicitly outside this
  package's task and verifier.

## B5 acceptance coverage

| Requirement | How this package covers it |
|---|---|
| Complete task, initial workspace, reference and verifier | `task.md`; `app/`; `mock_api/`; `solutions/reference`; `solutions/alt`; independent verifier; two negatives |
| Independently runnable/reproducible | Pinned Flutter/Dart and lockfiles; local pure-Dart API; positive and negative matrix; real HTTP smoke |
| Independent verifier; functionality/regression/correctness | 16 hidden tests with independent IDs, fault-injection transport, public seams, request assertions and UI/Orchestrator tests |
| Incomplete and evasion cases fail; different correct implementations pass | starter 2/16, incomplete 13/16, hardcoded 8/16; reference 16/16 and alt 16/16 |
| Source and authorization | `provenance.md`; `uniqueness.md`; `LICENSE`; `THIRD_PARTY_NOTICES.md`; explicit AI training/evaluation/modification permission |
| Performance/interaction | No numeric budget; interaction is exercised by the real local API, transport tests and widget flows |
| Platform scope | Android/iOS Flutter project; no real device build or Web/desktop build claimed |

## License

All original code, tests, fixtures, API implementation and documentation are
released under the MIT License (see `LICENSE`). The copyright holder explicitly
grants permission for use in AI model training, evaluation, benchmarking and
modification. See `provenance.md` for source records and
`THIRD_PARTY_NOTICES.md` for Flutter, Gradle and hosted dependency notices.
