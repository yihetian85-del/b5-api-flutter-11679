library;

import '../api/api_exception.dart';
import '../api/ferry_api.dart';
import '../models/ferry_models.dart';
import 'booking_journal.dart';
import 'reservation_machine.dart';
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
  })  : _idGenerator = idGenerator ?? _identity,
        _executor = RetryExecutor(policy: retryPolicy, sleep: sleep);

  final FerryApi api;
  final BookingJournal journal;
  final RetryPolicy retryPolicy;
  final RetryExecutor _executor;
  final String Function() _idGenerator;

  static int _sequence = 0;
  static String _identity() {
    _sequence += 1;
    return 'alt-${DateTime.now().microsecondsSinceEpoch}-$_sequence';
  }

  Exception _translate(FerryApiException error) {
    if (error.code == 'sailing_changed' || error.code == 'inventory_conflict') {
      final current = error.details['current'];
      if (current is Map<String, dynamic>) {
        return SailingChangedException(error.message, Sailing.fromJson(current));
      }
    }
    if (error.code == 'hold_expired' || error.code == 'hold_not_open') {
      return HoldExpiredException(error.message);
    }
    if (error.code == 'version_conflict' || error.code == 'already_cancelled') {
      final current = error.details['current'];
      if (current is Map<String, dynamic>) {
        return BookingVersionConflictException(
          error.message,
          Booking.fromJson(current),
        );
      }
    }
    return error;
  }

  Future<void> _release(String holdId, String key) async {
    try {
      await _executor.execute(
        () => api.releaseHold(holdId: holdId, idempotencyKey: key),
      );
    } catch (_) {
      // Best-effort compensation; keep the confirm failure as the primary error.
    }
  }

  ReservationMachine _machine() => ReservationMachine(
        api: api,
        journal: journal,
        executor: _executor,
        translate: _translate,
        release: _release,
      );

  Future<Booking> reserve({
    required Sailing sailing,
    required String seatClass,
    required int seats,
  }) async {
    if (seats < 1 || seats > 4) {
      throw ArgumentError.value(seats, 'seats', 'must be between 1 and 4');
    }
    final selected = sailing.seatClass(seatClass);
    if (selected == null) {
      throw ArgumentError.value(seatClass, 'seatClass', 'unknown seat class');
    }
    if (!sailing.isBookable) {
      throw StateError('sailing ${sailing.id} is not bookable');
    }
    if (await journal.readPending() != null) {
      throw StateError('an unfinished reservation is already pending');
    }
    final operation = _idGenerator();
    final pending = PendingReservation(
      operationId: operation,
      sailingId: sailing.id,
      seatClass: seatClass,
      seats: seats,
      expectedVersion: sailing.version,
      holdIdempotencyKey: _idGenerator(),
      confirmIdempotencyKey: _idGenerator(),
      releaseIdempotencyKey: _idGenerator(),
      paymentToken: 'alt-pay-$operation',
      createdAt: DateTime.now().toUtc(),
    );
    await journal.writePending(pending);
    try {
      return await _machine().drive(pending);
    } on RetryExhaustedException catch (error) {
      throw BookingOperationPendingException(error.cause);
    }
  }

  Future<Booking?> resumePending() async {
    final pending = await journal.readPending();
    if (pending == null) return null;
    try {
      return await _machine().drive(pending);
    } on RetryExhaustedException catch (error) {
      throw BookingOperationPendingException(error.cause);
    }
  }

  Future<Booking> cancel({
    required Booking booking,
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey ?? _idGenerator();
    try {
      return await _executor.execute(
        () => api.cancelBooking(
          bookingId: booking.id,
          expectedVersion: booking.version,
          idempotencyKey: key,
        ),
      );
    } on RetryExhaustedException catch (error) {
      throw BookingOperationPendingException(error.cause);
    } on FerryApiException catch (error) {
      throw _translate(error);
    }
  }
}
