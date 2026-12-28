# Reference implementation

A complete API-integration fix for `B5-API-FLUTTER-11679`.

```bash
flutter pub get
flutter analyze
flutter test
```

Result on the verified toolchain: **13/13 visible tests**, **16/16 hidden tests**.

What it fixes:

- `HttpFerryApi` sends the synthetic API key, cursor/limit query, JSON write
  bodies, distinct `Idempotency-Key` values, quoted `If-Match`, and maps the
  error envelope/`Retry-After` into typed `FerryApiException` values.
- `BookingCoordinator` performs hold → confirm as a rollback-aware operation:
  same-key retries up to 3 attempts, `Retry-After` handling, lost-response
  replay, hold release after definitive confirm failure, 410 hold expiry,
  409 class-version conflicts and typed conflicts.
- `PendingReservation` is persisted before hold and updated with `holdId`;
  `resumePending` reuses the original hold/confirm keys and payment token, and
  never creates a second hold or ticket.
- The sailing feed merges/de-duplicates pages and discards stale responses.
- The ticket tab exposes server versions, uses conditional cancellation, and
  presents `cancel-conflict` with a server-version refresh action.
- Android/iOS project files are the Flutter-generated mobile scaffold; the
  reference candidate itself only supplies `lib/`, `pubspec.yaml/lock` and
  visible tests. The app's local store defaults to a system temp journal and is
  injectable through `MemoryBookingJournal` / `FileBookingJournal`.

The reference coordinator is a straight-line `_continuePending` procedure with
a single retry loop. The hidden suite's independent transport double injects
independent IDs, 503s, 429s, lost-success responses, 409 conflicts and crashes;
the reference passes all of those checks.
