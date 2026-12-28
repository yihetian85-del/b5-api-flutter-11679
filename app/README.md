# 青岚渡口 — Flutter starter workspace

This is the intentionally incomplete API-integration starter for
`B5-API-FLUTTER-11679`. The guide app runs, lists sailings and shows details;
the booking integration is incomplete in the ways described in `../task.md`.

```bash
cd app
flutter pub get
flutter test
```

Initial visible result: **13 tests, 4 passed, 9 failed**. The four passing tests
cover the API-key/first-page shape, sailing detail/tickets, the first app page
and detail/fare estimate, and a lenient happy booking flow. The failures are the
advanced integration gaps:

- sailing pages overwrite instead of merging; the UI has no stale-response guard;
- writes omit `Idempotency-Key` / `If-Match` headers;
- the coordinator has no retry budget, no 429 handling, no hold-release
  compensation, no durable pending journal and no typed conflict translation;
- `resumePending` never recovers; cancel lacks the conditional headers.

Start the synthetic local API from the package root:

```bash
cd ../mock_api
dart pub get
dart run bin/server.dart --host 127.0.0.1 --port 8788
```

The initial App's omitted write headers are rejected with 428 by that complete
mock API. The visible test fake is deliberately lenient for the happy path so
the starter still demonstrates its basic screens. The contract and the required
public seams are in `../task.md`.

Manual run:

```bash
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8788
```

The app is mobile-only (Android/iOS); no Web/desktop build is claimed. The
release/verification path is Dart VM `flutter test` plus the local HTTP API.
Do not commit real credentials, add external network calls, or hard-code sample
sailing/booking IDs. The hidden suite uses independent IDs, a private
`FerryTransport` fake, and public injection points
(`QinglanFerryApp(api/journal/retryPolicy/sleep)`, `HttpFerryApi(transport:)`,
and `BookingCoordinator`).
