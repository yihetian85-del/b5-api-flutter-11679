# Alternative implementation

A second correct implementation for `B5-API-FLUTTER-11679`, with a different
orchestration/retry architecture while preserving the required public contract.

```bash
flutter pub get
flutter analyze
flutter test
```

Result on the verified toolchain: **13/13 visible tests**, **16/16 hidden tests**.

Architecture differences from the reference:

- `BookingCoordinator` is a thin facade over an explicit `ReservationMachine`
  that transition-loops between `holding` and `confirming` phases.
- Retries live in a separate `RetryExecutor`; the machine has no inline retry
  loop.
- Pending recovery is driven by the same phase machine, with the hold key
  reused when no `holdId` was persisted and the confirm key/payment token reused
  once a hold exists.
- The alternative uses its own idempotency-id generator and payment-token
  prefix (`alt-pay-...`), while satisfying the same API semantics.
- The app's public names, model shapes, widget keys, HTTP client surface and
  error types remain the shared contract. The hidden tests drive those public
  seams with independent data and faults.

The reference and alternative share the existing app UI shell and public model
surface because this is the application under test; the core API orchestration,
retry scheduler and recovery state flow are independently implemented.
