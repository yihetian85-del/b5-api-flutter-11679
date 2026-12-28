library;

import '../api/api_exception.dart';
import '../api/ferry_api.dart';
import '../models/ferry_models.dart';
import 'booking_journal.dart';
import 'retry_policy.dart';

class BookingOperationPendingException implements Exception {
  const BookingOperationPendingException(this.cause);

  final FerryApiException cause;

  @override
  String toString() => 'BookingOperationPendingException: $cause';
}

class SailingChangedException implements Exception {
  const SailingChangedException(this.message, this.current);

  final String message;
  final Sailing current;

  @override
  String toString() => 'SailingChangedException: $message';
}

class HoldExpiredException implements Exception {
  const HoldExpiredException(this.message);

  final String message;

  @override
  String toString() => 'HoldExpiredException: $message';
}

class BookingVersionConflictException implements Exception {
  const BookingVersionConflictException(this.message, this.current);

  final String message;
  final Booking current;

  @override
  String toString() => 'BookingVersionConflictException: $message';
}

class BookingCoordinator {
  BookingCoordinator({
    required this.api,
    required this.journal,
    this.retryPolicy = const RetryPolicy(),
    Future<void> Function(Duration)? sleep,
    String Function()? idGenerator,
  }) : _idGenerator = idGenerator ?? _defaultIdGenerator;

  final FerryApi api;
  final BookingJournal journal;
  final RetryPolicy retryPolicy;
  final String Function() _idGenerator;

  static int _counter = 0;

  static String _defaultIdGenerator() {
    _counter += 1;
    return 'starter-op-${DateTime.now().microsecondsSinceEpoch}-$_counter';
  }

  Future<Booking> reserve({
    required Sailing sailing,
    required String seatClass,
    required int seats,
  }) async {
    final operationId = _idGenerator();
    final hold = await api.createHold(
      sailingId: sailing.id,
      seatClass: seatClass,
      seats: seats,
      expectedVersion: sailing.version,
      idempotencyKey: _idGenerator(),
    );
    return api.confirmHold(
      holdId: hold.id,
      paymentToken: 'demo-pay-$operationId',
      idempotencyKey: _idGenerator(),
    );
  }

  Future<Booking?> resumePending() async => null;

  Future<Booking> cancel({
    required Booking booking,
    String? idempotencyKey,
  }) async {
    return api.cancelBooking(
      bookingId: booking.id,
      expectedVersion: booking.version,
      idempotencyKey: idempotencyKey ?? _idGenerator(),
    );
  }
}
