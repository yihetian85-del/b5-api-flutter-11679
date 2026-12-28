// Verifies the reference app's real dart:io HTTP client against the local pure
// Dart mock API. Run from the package root:
//   dart run verifier/real_api_smoke.dart
import '../solutions/reference/lib/src/api/ferry_api.dart';
import '../solutions/reference/lib/src/api/ferry_transport.dart';
import '../mock_api/lib/ferry_mock_api.dart';

Future<void> main() async {
  final mock = FerryMockApi();
  final server = await mock.bind(host: '127.0.0.1', port: 0);
  final transport = HttpFerryTransport(
    baseUrl: 'http://127.0.0.1:${server.port}',
  );
  final api = HttpFerryApi(transport: transport);

  final firstPage = await api.fetchSailings();
  if (firstPage.items.length != 5 || firstPage.total != 8) {
    throw StateError('unexpected first page');
  }
  final sailing = await api.fetchSailing('SAIL-11679-001');
  final hold = await api.createHold(
    sailingId: sailing.id,
    seatClass: 'upper',
    seats: 2,
    expectedVersion: sailing.version,
    idempotencyKey: 'real-smoke-hold',
  );
  final booking = await api.confirmHold(
    holdId: hold.id,
    paymentToken: 'demo-pay-real-smoke',
    idempotencyKey: 'real-smoke-confirm',
  );
  final cancelled = await api.cancelBooking(
    bookingId: booking.id,
    expectedVersion: booking.version,
    idempotencyKey: 'real-smoke-cancel',
  );
  if (!cancelled.isCancelled) {
    throw StateError('booking was not cancelled');
  }
  final bookings = await api.fetchBookings();
  if (bookings.total != 4) throw StateError('unexpected booking total');
  print('real HTTP smoke passed: ${booking.id} -> ${cancelled.status}');
  await mock.close();
}
