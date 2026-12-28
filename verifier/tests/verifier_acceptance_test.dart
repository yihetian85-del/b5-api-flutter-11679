import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qinglan_ferry/ferry_app.dart';

import 'support/hidden_ferry_transport.dart';

Future<void> useTallView(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> pumpApp(
  WidgetTester tester, {
  required HiddenFerryTransport transport,
  MemoryBookingJournal? journal,
  Future<void> Function(Duration)? sleep,
}) async {
  await tester.pumpWidget(
    QinglanFerryApp(
      key: UniqueKey(),
      api: HttpFerryApi(transport: transport),
      journal: journal ?? MemoryBookingJournal(),
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: sleep ?? (duration) async {},
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('hidden: API client sends key, cursor, body and write headers', () async {
    final transport = HiddenFerryTransport();
    final api = HttpFerryApi(transport: transport);
    final page = await api.fetchSailings();
    expect(page.total, 12);
    final listRequest = transport.requests.first;
    expect(listRequest.method, 'GET');
    expect(listRequest.path, '/api/v1/sailings');
    expect(listRequest.query['limit'], '5');
    expect(listRequest.headers['x-api-key'], 'b5-ferry-demo-11679');
    final sailing = await api.fetchSailing('HID-FL-11679-001');
    expect(sailing.version, 2);
    final hold = await api.createHold(
      sailingId: sailing.id,
      seatClass: 'standard',
      seats: 2,
      expectedVersion: sailing.version,
      idempotencyKey: 'hidden-hold-key',
    );
    final holdRequest = transport.requests.last;
    expect(holdRequest.headers['idempotency-key'], 'hidden-hold-key');
    expect(holdRequest.body?['expectedVersion'], 2);
    expect(holdRequest.body?['seats'], 2);
    expect(holdRequest.body?['seatClass'], 'standard');
    final booking = await api.confirmHold(
      holdId: hold.id,
      paymentToken: 'hidden-payment',
      idempotencyKey: 'hidden-confirm-key',
    );
    final confirmRequest = transport.requests.last;
    expect(confirmRequest.headers['idempotency-key'], 'hidden-confirm-key');
    expect(confirmRequest.body?['paymentToken'], 'hidden-payment');
    final cancelled = await api.cancelBooking(
      bookingId: booking.id,
      expectedVersion: booking.version,
      idempotencyKey: 'hidden-cancel-key',
    );
    expect(cancelled.isCancelled, isTrue);
    final cancelRequest = transport.requests.last;
    expect(cancelRequest.headers['if-match'], '"${booking.version}"');
    expect(cancelRequest.headers['idempotency-key'], 'hidden-cancel-key');
  });

  testWidgets('hidden: sailing pages merge and de-duplicate', (tester) async {
    await useTallView(tester);
    final transport = HiddenFerryTransport();
    await pumpApp(tester, transport: transport);
    expect(
      tester.widget<Text>(find.byKey(const Key('sailings-count'))).data,
      '共 12 班',
    );
    for (var index = 1; index <= 5; index++) {
      expect(
        find.byKey(Key('sailing-card-HID-FL-11679-${index.toString().padLeft(3, '0')}')),
        findsOneWidget,
      );
    }
    await tapKey(tester, 'sailings-load-more');
    expect(
      find.byKey(const Key('sailing-card-HID-FL-11679-001')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('sailing-card-HID-FL-11679-006')),
      findsOneWidget,
    );
    await tapKey(tester, 'sailings-load-more');
    expect(
      find.byKey(const Key('sailing-card-HID-FL-11679-001')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('sailing-card-HID-FL-11679-012')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('sailings-load-more')), findsNothing);
    final requests = transport.requests
        .where((request) =>
            request.method == 'GET' && request.path == '/api/v1/sailings')
        .toList();
    expect(requests, hasLength(3));
    expect(requests[1].query['cursor'], isNotNull);
    expect(requests[2].query['cursor'], isNotNull);
  });

  testWidgets('hidden: stale page is ignored after refresh', (tester) async {
    await useTallView(tester);
    final transport = HiddenFerryTransport();
    final gate = Completer<void>();
    var held = false;
    transport.beforeHandle = (request) async {
      if (!held &&
          request.method == 'GET' &&
          request.path == '/api/v1/sailings' &&
          request.query['cursor'] != null) {
        held = true;
        await gate.future;
      }
    };
    await pumpApp(tester, transport: transport);
    await tester.tap(find.byKey(const Key('sailings-load-more')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(held, isTrue);
    await tester.tap(find.byKey(const Key('sailings-refresh')));
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('sailing-card-HID-FL-11679-001')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('sailing-card-HID-FL-11679-006')),
      findsNothing,
    );
  });

  test('hidden: hold and confirm use distinct idempotency keys', () async {
    final transport = HiddenFerryTransport();
    final api = HttpFerryApi(transport: transport);
    final journal = MemoryBookingJournal();
    final coordinator = BookingCoordinator(
      api: api,
      journal: journal,
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (_) async {},
    );
    final sailing = await api.fetchSailing('HID-FL-11679-001');
    final booking = await coordinator.reserve(
      sailing: sailing,
      seatClass: 'standard',
      seats: 2,
    );
    expect(booking.seats, 2);
    final hold = transport.requests.firstWhere((request) => request.path.endsWith('/holds'));
    final confirm = transport.requests.firstWhere((request) => request.path.endsWith('/confirm'));
    expect(hold.headers['idempotency-key'], isNotEmpty);
    expect(confirm.headers['idempotency-key'], isNotEmpty);
    expect(
      hold.headers['idempotency-key'],
      isNot(confirm.headers['idempotency-key']),
    );
    expect(hold.body?['expectedVersion'], sailing.version);
    expect(confirm.body?['paymentToken'], isNotEmpty);
    expect(await journal.readPending(), isNull);
  });

  test('hidden: transient hold failures stop after three attempts', () async {
    final transport = HiddenFerryTransport()..failNextHold503 = 5;
    final api = HttpFerryApi(transport: transport);
    final journal = MemoryBookingJournal();
    final coordinator = BookingCoordinator(
      api: api,
      journal: journal,
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (_) async {},
    );
    final sailing = await api.fetchSailing('HID-FL-11679-002');
    await expectLater(
      coordinator.reserve(
        sailing: sailing,
        seatClass: 'standard',
        seats: 1,
      ),
      throwsA(isA<BookingOperationPendingException>()),
    );
    final holdRequests = transport.requests
        .where((request) => request.path.endsWith('/holds'))
        .toList();
    expect(holdRequests, hasLength(3));
    expect(
      holdRequests.map((request) => request.headers['idempotency-key']).toSet(),
      hasLength(1),
    );
    expect(await journal.readPending(), isNotNull);
  });

  test('hidden: 429 waits for Retry-After before retry', () async {
    final transport = HiddenFerryTransport()
      ..rateLimitNextHold = true
      ..retryAfter = const Duration(seconds: 5);
    final sleeps = <Duration>[];
    final api = HttpFerryApi(transport: transport);
    final coordinator = BookingCoordinator(
      api: api,
      journal: MemoryBookingJournal(),
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (duration) async => sleeps.add(duration),
    );
    final sailing = await api.fetchSailing('HID-FL-11679-003');
    await coordinator.reserve(sailing: sailing, seatClass: 'standard', seats: 1);
    expect(sleeps, contains(const Duration(seconds: 5)));
  });

  test('hidden: lost confirm response replays without a second booking',
      () async {
    final transport = HiddenFerryTransport()..loseNextConfirmResponse = true;
    final api = HttpFerryApi(transport: transport);
    final coordinator = BookingCoordinator(
      api: api,
      journal: MemoryBookingJournal(),
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (_) async {},
    );
    final sailing = await api.fetchSailing('HID-FL-11679-001');
    final booking = await coordinator.reserve(
      sailing: sailing,
      seatClass: 'standard',
      seats: 1,
    );
    expect(booking.id, isNotEmpty);
    final bookings = await api.fetchBookings();
    expect(bookings.total, 9);
    final confirms = transport.requests
        .where((request) => request.path.endsWith('/confirm'))
        .toList();
    expect(confirms, hasLength(2));
    expect(
      confirms.map((request) => request.headers['idempotency-key']).toSet(),
      hasLength(1),
    );
  });

  test('hidden: definitive confirm failure releases hold and clears journal',
      () async {
    final transport = HiddenFerryTransport()..failNextConfirmValidation = true;
    final api = HttpFerryApi(transport: transport);
    final journal = MemoryBookingJournal();
    final coordinator = BookingCoordinator(
      api: api,
      journal: journal,
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (_) async {},
    );
    final sailing = await api.fetchSailing('HID-FL-11679-002');
    await expectLater(
      coordinator.reserve(sailing: sailing, seatClass: 'standard', seats: 1),
      throwsA(isA<FerryApiException>()),
    );
    expect(
      transport.requests.where((request) => request.method == 'DELETE'),
      hasLength(1),
    );
    expect(await journal.readPending(), isNull);
  });

  test('hidden: exhausted confirm retries stay journaled and resume', () async {
    final transport = HiddenFerryTransport()..failNextConfirm503 = 3;
    final api = HttpFerryApi(transport: transport);
    final journal = MemoryBookingJournal();
    final coordinator = BookingCoordinator(
      api: api,
      journal: journal,
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (_) async {},
    );
    final sailing = await api.fetchSailing('HID-FL-11679-002');
    await expectLater(
      coordinator.reserve(sailing: sailing, seatClass: 'standard', seats: 1),
      throwsA(isA<BookingOperationPendingException>()),
    );
    final pending = await journal.readPending();
    expect(pending, isNotNull);
    expect(pending!.holdId, isNotNull);
    final booking = await coordinator.resumePending();
    expect(booking, isNotNull);
    expect(await journal.readPending(), isNull);
    expect(
      transport.requests.where((request) => request.path.endsWith('/holds')),
      hasLength(1),
    );
  });

  testWidgets('hidden: app restart resumes a journaled confirmation',
      (tester) async {
    final transport = HiddenFerryTransport()..failNextConfirm503 = 3;
    final api = HttpFerryApi(transport: transport);
    final journal = MemoryBookingJournal();
    final first = BookingCoordinator(
      api: api,
      journal: journal,
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (_) async {},
    );
    final sailing = await api.fetchSailing('HID-FL-11679-004');
    await expectLater(
      first.reserve(sailing: sailing, seatClass: 'standard', seats: 1),
      throwsA(isA<BookingOperationPendingException>()),
    );
    expect(await journal.readPending(), isNotNull);
    await useTallView(tester);
    await pumpApp(tester, transport: transport, journal: journal);
    await tapKey(tester, 'tab-bookings');
    expect(
      find.byKey(const Key('booking-card-HID-BKG-11679-100')),
      findsOneWidget,
    );
    expect(await journal.readPending(), isNull);
  });

  test('hidden: hold expiry clears the journal without a release', () async {
    final transport = HiddenFerryTransport()..expireNextHold = true;
    final api = HttpFerryApi(transport: transport);
    final journal = MemoryBookingJournal();
    final coordinator = BookingCoordinator(
      api: api,
      journal: journal,
      retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
      sleep: (_) async {},
    );
    final sailing = await api.fetchSailing('HID-FL-11679-002');
    await expectLater(
      coordinator.reserve(sailing: sailing, seatClass: 'standard', seats: 1),
      throwsA(isA<HoldExpiredException>()),
    );
    expect(await journal.readPending(), isNull);
    expect(
      transport.requests.where((request) => request.method == 'DELETE'),
      isEmpty,
    );
  });

  testWidgets('hidden: sailing version conflict refreshes the detail',
      (tester) async {
    await useTallView(tester);
    final transport = HiddenFerryTransport()..failNextHoldSailingChanged = true;
    await pumpApp(tester, transport: transport);
    await tapKey(tester, 'sailing-card-HID-FL-11679-001');
    await tapKey(tester, 'reserve-button');
    expect(find.byKey(const Key('sailing-changed')), findsOneWidget);
    expect(find.textContaining('班次版本 3'), findsOneWidget);
    expect(
      transport.requests.where((request) => request.path.endsWith('/holds')),
      hasLength(1),
    );
  });

  testWidgets('hidden: cancel uses If-Match and updates the booking status',
      (tester) async {
    await useTallView(tester);
    final transport = HiddenFerryTransport();
    await pumpApp(tester, transport: transport);
    await tapKey(tester, 'tab-bookings');
    await tapKey(tester, 'cancel-booking-HID-BKG-11679-008');
    expect(
      tester.widget<Text>(find.byKey(const Key('booking-status-HID-BKG-11679-008'))).data,
      '已退票',
    );
    final cancel = transport.requests
        .where((request) => request.path.endsWith('/cancel'))
        .single;
    expect(cancel.headers['if-match'], '"1"');
    expect(cancel.headers['idempotency-key'], isNotEmpty);
  });

  testWidgets('hidden: cancel version conflict is shown without blind retry',
      (tester) async {
    await useTallView(tester);
    final transport = HiddenFerryTransport()..failNextCancelConflict = true;
    await pumpApp(tester, transport: transport);
    await tapKey(tester, 'tab-bookings');
    await tapKey(tester, 'cancel-booking-HID-BKG-11679-008');
    expect(find.byKey(const Key('cancel-conflict')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('cancel-conflict-version'))).data,
      '服务端版本 2',
    );
    expect(
      transport.requests.where((request) => request.path.endsWith('/cancel')),
      hasLength(1),
    );
  });

  testWidgets('hidden: 401 is surfaced once without a retry loop',
      (tester) async {
    await useTallView(tester);
    final transport = HiddenFerryTransport()..unauthorized = true;
    await pumpApp(tester, transport: transport);
    expect(find.byKey(const Key('sailings-error')), findsOneWidget);
    expect(find.text('联调凭据无效'), findsOneWidget);
    final gets = transport.requests.where((request) => request.method == 'GET').toList();
    expect(gets.length, lessThanOrEqualTo(2));
    expect(gets.where((request) => request.path == '/api/v1/sailings'), hasLength(1));
  });

  testWidgets('hidden: bookings paginate and expose older tickets', (tester) async {
    await useTallView(tester);
    final transport = HiddenFerryTransport();
    await pumpApp(tester, transport: transport);
    await tapKey(tester, 'tab-bookings');
    expect(
      tester.widget<Text>(find.byKey(const Key('bookings-count'))).data,
      '共 8 张',
    );
    await tapKey(tester, 'bookings-load-more');
    expect(
      find.byKey(const Key('booking-card-HID-BKG-11679-001')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('bookings-load-more')), findsNothing);
  });
}
