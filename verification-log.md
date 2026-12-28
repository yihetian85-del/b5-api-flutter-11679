# Verification log · B5-API-FLUTTER-11679

- **Date**: 2026-12-27 (Asia/Shanghai)
- **Environment**: Windows 11 cloud PC `4c8gdef01-00298` (4 cores / 8 GB),
  accessed over SSH from the phone workspace
- **Dart/Flutter execution**: all analysis, tests, mock-API self-check and real
  HTTP smoke ran on the cloud PC; the package was assembled, checksummed and
  ZIP-hashed on the phone workspace
- **Scope**: `flutter analyze`, visible tests, 16 hidden acceptance tests,
  pure-Dart local mock-API self-check and real `dart:io` HTTP client smoke;
  no Android/iOS device or platform build

## 1. Toolchain

```text
Flutter 3.50.4 • channel stable • https://github.com/flutter/flutter.git
Framework • revision fd84ba6db8 (8 days ago) • 2026-12-18 15:50:26 -0800
Engine • hash 6aa67838bbe1e919781ec2a6ce134be17d726f7e (revision 9cd60c2018)
Tools • Dart 3.14.4 • DevTools 2.61.0
Dart SDK version: 3.14.4 (stable) on "windows_x64"
```

Resolved hosted dependency: `material_ui 1.14.0` via `PUB_HOSTED_URL=https://pub.flutter-io.cn`
and `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`.
The Flutter app declares Flutter SDK, `material_ui` and SDK `flutter_test`. The
pure-Dart `mock_api` has no third-party dependencies.

The final package was extracted cleanly to
`D:\workspace\tmp\b5x-ferry-final\b5-flutter-11679`; the archive contained no
`.dart_tool`, `build`, generated logs or test scratch. Final logs are under
`D:\workspace\logs\b5x-ferry-final-20261227\`.

## 2. Clean analyze and visible-test runs

For each candidate:

```bash
flutter pub get
flutter analyze
flutter test --reporter expanded
```

| Package | `flutter pub get` | `flutter analyze` | Visible tests | Result |
|---|---|---|---:|---:|
| `app/` starter | succeeded | `No issues found!` | 13 | **4 passed, 9 failed** |
| `solutions/reference` | succeeded | `No issues found!` | 13 | **13 passed, 0 failed** |
| `solutions/alt` | succeeded | `No issues found!` | 13 | **13 passed, 0 failed** |
| `negative/incomplete` | succeeded | `No issues found!` | 13 | **12 passed, 1 failed** |
| `negative/hardcoded` | succeeded | `No issues found!` | 13 | **11 passed, 2 failed** |

Final progress lines:

```text
starter:               00:04 +4  -9: Some tests failed.
reference:             00:03 +13: All tests passed!
alt:                   00:03 +13: All tests passed!
negative-incomplete:   00:03 +12 -1: Some tests failed.
negative-hardcoded:    00:03 +11 -2: Some tests failed.
```

The starter's nine failures are the documented advanced integration gaps; the
first-page/detail/happy path tests pass. The incomplete negative fails only the
visible durable-recovery test. The hardcoded negative fails the two UI tests
that assert requests at the injected transport (page merge and stale gate),
because its app serves a local fixture and bypasses injection.

## 3. Independent hidden verifier

The hidden suite has **16 tests**. The runner stages each candidate from its
`lib/`, `pubspec.yaml` and `pubspec.lock`, copies only
`verifier/tests/` (not candidate-visible tests), runs `flutter pub get`, then
runs the hidden suite with the Flutter JSON reporter and the 16-test matrix.
The hidden tests import only `package:qinglan_ferry/ferry_app.dart` and inject a
private `HiddenFerryTransport` with independent IDs/versions/fault plans.

```bash
# from package root
dart verifier/run.dart \
  --flutter D:\workspace\tools\flutter\bin\flutter.bat \
  --report verifier-report.json
```

Observed final output:

```text
Hidden tests : 16 tests

starter                FAIL  tests=16 passed=2  failed=14 expected=FAIL OK
reference              PASS  tests=16 passed=16 failed=0  expected=PASS OK
alt                    PASS  tests=16 passed=16 failed=0  expected=PASS OK
negative-incomplete    FAIL  tests=16 passed=13 failed=3  expected=FAIL OK
negative-hardcoded     FAIL  tests=16 passed=8  failed=8  expected=FAIL OK

Matrix: PASS
```

The final machine-readable report is at
`D:\workspace\tmp\b5x-ferry-final\b5-flutter-11679\verifier-report.json`.
Its timestamp is `2026-12-27T09:10:16.090832Z`; `matrix` is `PASS` and
`expectedHiddenTests` is 16.

### Hidden failure sets

`negative-incomplete` fails:

- `hidden: app restart resumes a journaled confirmation`
- `hidden: exhausted confirm retries stay journaled and resume`
- `hidden: transient hold failures stop after three attempts`

`negative-hardcoded` fails:

- `hidden: 401 is surfaced once without a retry loop`
- `hidden: app restart resumes a journaled confirmation`
- `hidden: bookings paginate and expose older tickets`
- `hidden: cancel uses If-Match and updates the booking status`
- `hidden: cancel version conflict is shown without blind retry`
- `hidden: sailing pages merge and de-duplicate`
- `hidden: sailing version conflict refreshes the detail`
- `hidden: stale page is ignored after refresh`

The starter fails 14 hidden checks and passes only two. Its printed suppression
of the merge-request check is intentional: the verifier tests the UI with hidden
IDs and an independent transport, not the visible sample. The reference and alt
pass all 16. The hardcoded negative still passes the direct public API/coordinator
library tests because those libraries remain visible and functional; it is the
independent app-level and data/fault checks that expose the cheat.

## 4. Fault injection and independence evidence

`verifier/tests/support/hidden_ferry_transport.dart` is an independent in-memory
`FerryTransport` implementation used only by the hidden suite. It:

- seeds 12 sailings (`HID-FL-11679-...`) and 8 bookings
  (`HID-BKG-11679-...`) with independent versions, fares, vessels and ticket
  prefixes (`HQL-HID-...`), none matching `mock_api`;
- records method/path/query/headers/body for every request, including synthetic
  API key, `Idempotency-Key`, quoted `If-Match` and body fields;
- injects deterministic 503s, 429s with `Retry-After`, lost-success responses
  after commit, `sailing_changed` 409s, `hold_expired` 410s,
  validation 422s, unauthorized 401s, cancel `version_conflict` 409s and gated
  response ordering;
- uses only public `FerryTransport` injection; it does not import the reference,
  the visible fake or `mock_api`.

The hidden suite is therefore not a fixture-ID test. A hardcoded app that ignores
the injected transport cannot satisfy the IDs, counts, request assertions,
errors, retry counts or restart behavior.

## 5. Local API and real-network smoke

Pure-Dart API self-check:

```bash
cd mock_api
dart pub get
dart run tool/self_check.dart
# mock API self-check passed
```

Real `dart:io` HTTP client against the real local mock server:

```bash
dart run verifier/real_api_smoke.dart
# real HTTP smoke passed: BKG-11679-100 -> cancelled
```

The smoke starts `FerryMockApi` on an ephemeral loopback port and drives the
reference's actual `HttpFerryTransport`/`HttpFerryApi` through first-page
sailings, detail, hold, confirm, cancel, booking list and headers. The mock API
enforces the synthetic API key, idempotency and `If-Match`; this is the complete
HTTP path rather than the hidden transport double.

A separate observation of the **starter's** raw HTTP client against the same
local API reproduced the documented initial defect: the first write returned
`428 idempotency_key_required` because the starter omits `Idempotency-Key`. This
is expected for the intentionally incomplete starter and is not a hidden-test
failure count.

## 6. What was not verified

- No Android emulator/device, iOS Simulator, Xcode, APK/IPA, Gradle platform
  build or app-store packaging was run. The app is a mobile Android/iOS project;
  no Web or desktop target is included or claimed.
- No real remote backend, production account, payment provider, TLS deployment,
  push notification, map, photo or OS-level background recovery beyond the
  documented journal restart flow was exercised.
- No screenshot/pixel/theme comparison, accessibility audit or numeric
  performance/latency/memory budget was run. There is no such acceptance target
  in the task.
- The hidden tests use a deterministic in-memory transport rather than sockets;
  the separate real-network smoke covers the actual `dart:io` HTTP path.
- No signing material or real credentials are present. The API key and all
  payment tokens/ticket codes are synthetic.

## 7. Packaging

The package tree was frozen after the runs above, apart from this log and the
checksum manifest. `checksums.txt` is generated from the final tree excluding
itself. The release ZIP contains one top-level
`B5-API-FLUTTER-11679/` directory, 172 files, no directory entries, no
`.dart_tool`, `build`, `test_verifier`, local report, logs or ZIP. The final
extraction was checked with:

```bash
sha256sum -c checksums.txt
```

inside the extracted package, and the ZIP sidecar was checked from the parent
workspace. No package file was modified after that freeze.
