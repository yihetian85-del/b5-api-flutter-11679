import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qinglan_ferry/ferry_app.dart';

import 'support/visible_ferry_transport.dart';

Future<void> useTallView(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> pumpFerryApp(
  WidgetTester tester, {
  required VisibleFerryTransport transport,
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
  group('visible API contract', () {
    test('first sailing page carries the local API key and cursor contract', () async {
      final transport = VisibleFerryTransport();
      final api = HttpFerryApi(transport: transport);
      final page = await api.fetchSailings();
      expect(page.items.length, 5);
      expect(page.total, 8);
      expect(page.nextCursor, isNotNull);
      expect(page.items.first.id, 'SAIL-11679-001');
      final request = transport.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/api/v1/sailings');
      expect(request.query['limit'], '5');
      expect(request.headers['x-api-key'], 'b5-ferry-demo-11679');
    });

    test('sailing detail and tickets expose server values', () async {
      final transport = VisibleFerryTransport();
      final api = HttpFerryApi(transport: transport);
      final sailing = await api.fetchSailing('SAIL-11679-004');
      expect(sailing.id, 'SAIL-11679-004');
      expect(sailing.seatClasses.length, 2);
      expect(sailing.version, 1);
      final bookings = await api.fetchBookings();
      expect(bookings.total, 3);
      expect(bookings.items.first.id, isNotEmpty);
    });
  });

  group('visible app flow', () {
    testWidgets('first page, detail, class selection and fare estimate work',
        (tester) async {
      await useTallView(tester);
      final transport = VisibleFerryTransport();
      await pumpFerryApp(tester, transport: transport);
      expect(find.byKey(const Key('sailings-count')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('sailings-count'))).data,
        '共 8 班',
      );
      await tapKey(tester, 'sailing-card-SAIL-11679-001');
      expect(find.byKey(const Key('sailing-detail')), findsOneWidget);
      await tapKey(tester, 'seats-plus');
      expect(
        tester.widget<Text>(find.byKey(const Key('selected-seats'))).data,
        '2 张',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('booking-total'))).data,
        '合计 ¥76.00',
      );
    });

    testWidgets('a happy reservation creates one ticket and updates the list',
        (tester) async {
      await useTallView(tester);
      final transport = VisibleFerryTransport();
      await pumpFerryApp(tester, transport: transport);
      await tapKey(tester, 'sailing-card-SAIL-11679-001');
      await tapKey(tester, 'reserve-button');
      expect(find.byKey(const Key('booking-success')), findsOneWidget);
      expect(find.textContaining('已出票'), findsWidgets);
      await tapKey(tester, 'sailing-detail-close');
      await tapKey(tester, 'tab-bookings');
      expect(find.byKey(const Key('booking-card-BKG-11679-100')), findsOneWidget);
    });

    testWidgets('load more merges and de-duplicates sailing pages',
        (tester) async {
      await useTallView(tester);
      final transport = VisibleFerryTransport();
      await pumpFerryApp(tester, transport: transport);
      await tapKey(tester, 'sailings-load-more');
      expect(find.byKey(const Key('sailing-card-SAIL-11679-006')), findsOneWidget);
      expect(find.byKey(const Key('sailing-card-SAIL-11679-008')), findsOneWidget);
      expect(find.byKey(const Key('sailing-card-SAIL-11679-001')), findsOneWidget);
      final getRequests = transport.requests
          .where((request) =>
              request.method == 'GET' && request.path == '/api/v1/sailings')
          .toList();
      expect(getRequests, hasLength(2));
      expect(getRequests.last.query['cursor'], 'offset:5');
    });

    testWidgets('an older page response is discarded after refresh',
        (tester) async {
      await useTallView(tester);
      final transport = VisibleFerryTransport();
      final gate = Completer<void>();
      var heldLoadMore = false;
      transport.beforeHandle = (request) async {
        if (!heldLoadMore &&
            request.method == 'GET' &&
            request.path == '/api/v1/sailings' &&
            request.query['cursor'] != null) {
          heldLoadMore = true;
          await gate.future;
        }
      };
      await pumpFerryApp(tester, transport: transport);
      await tester.tap(find.byKey(const Key('sailings-load-more')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(heldLoadMore, isTrue);
      await tester.tap(find.byKey(const Key('sailings-refresh')));
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sailing-card-SAIL-11679-001')), findsOneWidget);
      expect(find.byKey(const Key('sailing-card-SAIL-11679-006')), findsNothing);
    });
  });

  group('visible booking integration', () {
    test('hold and confirm use separate idempotency keys', () async {
      final transport = VisibleFerryTransport();
      final api = HttpFerryApi(transport: transport);
      final coordinator = BookingCoordinator(
        api: api,
        journal: MemoryBookingJournal(),
        retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
        sleep: (_) async {},
      );
      final sailing = await api.fetchSailing('SAIL-11679-001');
      final booking = await coordinator.reserve(
        sailing: sailing,
        seatClass: 'standard',
        seats: 2,
      );
      expect(booking.seats, 2);
      final holdRequest = transport.requests
          .firstWhere((request) => request.path.endsWith('/holds'));
      final confirmRequest = transport.requests
          .firstWhere((request) => request.path.endsWith('/confirm'));
      expect(holdRequest.headers['idempotency-key'], isNotNull);
      expect(confirmRequest.headers['idempotency-key'], isNotNull);
      expect(holdRequest.headers['idempotency-key'],
          isNot(confirmRequest.headers['idempotency-key']));
      expect(holdRequest.body?['expectedVersion'], 1);
      expect(holdRequest.body?['seats'], 2);
      expect((confirmRequest.body?['paymentToken'] as String).isNotEmpty, isTrue);
    });

    test('503s retry the same hold key at most three attempts', () async {
      final transport = VisibleFerryTransport()..failNextHold503 = 2;
      final api = HttpFerryApi(transport: transport);
      final coordinator = BookingCoordinator(
        api: api,
        journal: MemoryBookingJournal(),
        retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
        sleep: (_) async {},
      );
      final sailing = await api.fetchSailing('SAIL-11679-002');
      await coordinator.reserve(sailing: sailing, seatClass: 'standard', seats: 1);
      final holdRequests = transport.requests
          .where((request) => request.path.endsWith('/holds'))
          .toList();
      expect(holdRequests, hasLength(3));
      expect(
        holdRequests.map((request) => request.headers['idempotency-key']).toSet(),
        hasLength(1),
      );
    });

    test('429 waits for Retry-After before retrying', () async {
      final transport = VisibleFerryTransport()
        ..rateLimitNextHold = true
        ..retryAfter = const Duration(seconds: 3);
      final sleeps = <Duration>[];
      final api = HttpFerryApi(transport: transport);
      final coordinator = BookingCoordinator(
        api: api,
        journal: MemoryBookingJournal(),
        retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
        sleep: (duration) async => sleeps.add(duration),
      );
      final sailing = await api.fetchSailing('SAIL-11679-003');
      await coordinator.reserve(sailing: sailing, seatClass: 'standard', seats: 1);
      expect(sleeps, contains(const Duration(seconds: 3)));
    });

    test('a lost confirm response replays without a second booking', () async {
      final transport = VisibleFerryTransport()..loseNextConfirmResponse = true;
      final api = HttpFerryApi(transport: transport);
      final journal = MemoryBookingJournal();
      final coordinator = BookingCoordinator(
        api: api,
        journal: journal,
        retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
        sleep: (_) async {},
      );
      final sailing = await api.fetchSailing('SAIL-11679-001');
      final booking = await coordinator.reserve(
        sailing: sailing,
        seatClass: 'standard',
        seats: 1,
      );
      expect(booking.id, isNotEmpty);
      final bookings = await api.fetchBookings();
      expect(bookings.total, 4);
      expect(await journal.readPending(), isNull);
    });

    test('a definitive confirm failure releases its hold and clears the journal',
        () async {
      final transport = VisibleFerryTransport()..failNextConfirmValidation = true;
      final api = HttpFerryApi(transport: transport);
      final journal = MemoryBookingJournal();
      final coordinator = BookingCoordinator(
        api: api,
        journal: journal,
        retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
        sleep: (_) async {},
      );
      final sailing = await api.fetchSailing('SAIL-11679-002');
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

    test('exhausted retries stay journaled and resume without re-holding',
        () async {
      final transport = VisibleFerryTransport()..failNextConfirm503 = 3;
      final api = HttpFerryApi(transport: transport);
      final journal = MemoryBookingJournal();
      final coordinator = BookingCoordinator(
        api: api,
        journal: journal,
        retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
        sleep: (_) async {},
      );
      final sailing = await api.fetchSailing('SAIL-11679-002');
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
        transport.requests
            .where((request) => request.path.endsWith('/holds'))
            .length,
        1,
      );
    });

    test('cancel uses If-Match and idempotency and returns the server version',
        () async {
      final transport = VisibleFerryTransport();
      final api = HttpFerryApi(transport: transport);
      final coordinator = BookingCoordinator(
        api: api,
        journal: MemoryBookingJournal(),
        retryPolicy: const RetryPolicy(baseDelay: Duration.zero),
        sleep: (_) async {},
      );
      final bookings = await api.fetchBookings();
      final booking = bookings.items.firstWhere((item) => item.id == 'BKG-11679-001');
      final cancelled = await coordinator.cancel(booking: booking);
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.version, 2);
      final cancelRequest = transport.requests
          .firstWhere((request) => request.path.endsWith('/cancel'));
      expect(cancelRequest.headers['if-match'], '"1"');
      expect(cancelRequest.headers['idempotency-key'], isNotNull);
    });
  });
}
