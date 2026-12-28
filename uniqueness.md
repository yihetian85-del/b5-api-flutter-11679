# Uniqueness and non-overlap statement

## Task profile

- Package: `B5-API-FLUTTER-11679`
- Source listing: ClawHunt `#11679` / problem `20692`
- Type: B5 接口联调 · Flutter 移动端 · 困难
- Scenario: “青岚渡口” — ferry-ticket counter with a multi-step hold/confirm
  booking saga, crash-recovery journal and conditional cancellation
- Core axes: cursor pagination/stale responses, a two-write booking saga,
  idempotency keys, lost-success replay, bounded retries and 429 `Retry-After`,
  hold release and a durable pending reservation, app-restart recovery,
  versioned cancellation, transport-level injection and public seams
- Verification: 16 hidden tests with an independent 12-sailing/8-booking seed,
  independent fault-injecting `FerryTransport`, public `HttpFerryApi`/app seams
  plus direct `BookingCoordinator` tests

## Why this belongs to this B5 category

This is interface integration, not feature building or deployment. The hard
problems are at API boundaries: an opaque cursor can lose or duplicate pages; a
booking is two dependent writes whose response can be lost; retries must reuse
keys; failed confirmation must compensate a hold; the operation must survive a
process restart; and cancellation must use optimistic concurrency. The app's
visible screens exist to make those API behaviors observable.

## Distinction from all earlier packages in this workspace

- `B5-API-FLUTTER-11678` is “巡检回传”: field-inspection forms, offline
  browsing, a persistent outbox, versioned drafts/submissions and an on-device
  conflict-resolution panel. Its API, entities, task rounds, public seam
  (`HttpOverrides`-based HTTP interception instead of a `FerryTransport`),
  fixtures and verifier are different. This package's “青岚渡口” is a ferry
  booking saga with holds, confirmation, compensation and restart recovery;
  it does not reuse that app, UI, API entities, text, tests or hidden suite.
- `B5-XPLAT-FLUTTER-11923` is responsive/cross-platform library circulation;
  no library data or layout work appears here.
- `B5-FEATURE-FLUTTER-10234` is a tabletop scorekeeper feature task; no games,
  scoring or session/history logic appears here.
- `B5-DEPLOY-FLUTTER-11436` is the night-market deployment task; no deployment,
  release pipeline, PWA or mobile signing work appears here.
- The source listing for this package is `#11679`/`20692`, a different
  API-integration brief from the earlier API package `#11678`/`20691`.

## Deliberate uniqueness features

1. **Two-phase booking saga** (`hold` → `confirm` → optional `release`) with
   separate idempotency keys and a synthetic payment token.
2. **Lost-success replay** at the transport boundary: a confirm commits, then
   returns 503; replay with the same key returns the original booking.
3. **Crash-recovery journal** with original hold/confirm keys and hold id,
   exercised by retry exhaustion and a fresh app restart.
4. **Compensation semantics** for definitive confirm failure and explicit
   no-release behavior on 410 hold expiry.
5. **Versioned cancellation** with `If-Match`, a server-version conflict panel
   and no blind retry.
6. **Public injection seam** `FerryTransport` through the real `HttpFerryApi`,
   not just a fake API interface or an SDK-level override. The hidden double
   records wire-level paths/query/header/body and injects deterministic faults.
7. **Two different correct orchestration architectures**: straight-line
   coordinator versus phase machine + retry executor.
8. **Two distinct escape controls**: missing durability and sample-ID
   hardcoding.

## Anti-duplication verification

- Public mock seed uses 8 sailings/3 bookings; hidden seed uses 12/8 with
  `HID-FL-...`/`HID-BKG-...`, different versions, fares, ticket prefix and
  faults.
- Hidden tests import only the public barrel and public injected objects. They
  do not import candidate code, visible support or the local mock API.
- Hidden tests run against a transport implementation held only by the verifier;
  hardcoding `mock_api`'s items cannot satisfy the UI or model assertions.
- The visible suite is not copied into the verifier project, so weakening or
  skipping visible tests cannot make a candidate pass hidden.
- The hardcoded negative still passes the direct API/coordinator tests because
  the public library is intact; it fails 8 hidden UI/data/recovery checks. That
  demonstrates why the hidden suite is not a copy of visible fixture tests.
- All new API endpoint names (`sailings`, `holds`, `bookings`), error codes,
  status flow, scenarios and synthetic IDs were authored for this ferry task.

## How to inspect

1. Read `task.md` and `README.md`; compare with `../b5-flutter-11678/task.md`
   and its app/API entities.
2. Inspect `mock_api/lib/ferry_mock_api.dart` and
   `verifier/tests/support/hidden_ferry_transport.dart`.
3. Inspect the two implementations’ `lib/src/booking/`: reference
   `booking_coordinator.dart` versus alt `reservation_machine.dart` +
   `retry_executor` in `reservation_machine.dart`.
4. Run `dart verifier/run.dart` and compare the recorded matrix.
