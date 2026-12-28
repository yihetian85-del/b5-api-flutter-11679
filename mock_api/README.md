# 青岚渡口 local mock API

Pure-Dart, in-memory HTTP implementation of the contract in `../task.md`. It uses
no database, credentials, external services or third-party packages. Restarting
the process resets all sailings, holds, bookings and idempotency records.

```bash
cd mock_api
dart pub get
dart run bin/server.dart --host 127.0.0.1 --port 8788
```

The synthetic development key is `X-Api-Key: b5-ferry-demo-11679`; it is not a
real credential. The app defaults to `http://127.0.0.1:8788` and can be changed
with `--dart-define=API_BASE_URL=...` when adapted by the app's main.

Contract self-check:

```bash
dart run tool/self_check.dart
```

The hidden verifier does not reuse this server. It has its own independent
seed data and fault-injecting `FerryTransport` double with different IDs.
