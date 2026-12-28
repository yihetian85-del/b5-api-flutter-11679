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
  })  : _sleep = sleep,
        _idGenerator = idGenerator ?? _defaultIdGenerator;

  final FerryApi api;
  final BookingJournal journal;
  final RetryPolicy retryPolicy;
  final Future<void> Function(Duration)? _sleep;
  final String Function() _idGenerator;

  static int _counter = 0;

  static String _defaultIdGenerator() {
    _counter += 1;
    return 'op-${DateTime.now().microsecondsSinceEpoch}-$_counter';
  }

  Future<void> _delay(Duration duration) async {
    if (duration <= Duration.zero) return;
    if (_sleep != null) {
      await _sleep(duration);
    } else {
      await Future<void>.delayed(duration);
    }
  }

  Future<T> _withRetry<T>(Future<T> Function() call) async {
    FerryApiException? last;
    final attempts = retryPolicy.maxAttempts < 1 ? 1 : retryPolicy.maxAttempts;
    for (var attempt = 1; attempt <= attempts; attempt++) {
      try {
        return await call();
      } on FerryApiException catch (error) {
        if (!error.isTransient) rethrow;
        last = error;
        if (attempt == attempts) break;
        await _delay(retryPolicy.delayFor(attempt, error.retryAfter));
      }
    }
    throw BookingOperationPendingException(last!);
  }

  Exception _translate(FerryApiException error) {
    if (error.code == 'sailing_changed' || error.code == 'inventory_conflict') {
      final current = error.details['current'];
      if (current is Map<String, dynamic>) {
        return SailingChangedException(
          error.message,
          Sailing.fromJson(current),
        );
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

    final operationId = _idGenerator();
    final pending = PendingReservation(
      operationId: operationId,
      sailingId: sailing.id,
      seatClass: seatClass,
      seats: seats,
      expectedVersion: sailing.version,
      holdIdempotencyKey: _idGenerator(),
      confirmIdempotencyKey: _idGenerator(),
      releaseIdempotencyKey: _idGenerator(),
      paymentToken: 'demo-pay-$operationId',
      createdAt: DateTime.now().toUtc(),
    );
    await journal.writePending(pending);
    return _continuePending(pending);
  }

  Future<Booking?> resumePending() async {
    final pending = await journal.readPending();
    if (pending == null) return null;
    return _continuePending(pending);
  }

  Future<Booking> _continuePending(PendingReservation initial) async {
    var pending = initial;
    if (pending.holdId == null) {
      try {
        final hold = await _withRetry(
          () => api.createHold(
            sailingId: pending.sailingId,
            seatClass: pending.seatClass,
            seats: pending.seats,
            expectedVersion: pending.expectedVersion,
            idempotencyKey: pending.holdIdempotencyKey,
          ),
        );
        pending = pending.withHoldId(hold.id);
        await journal.writePending(pending);
      } on BookingOperationPendingException {
        rethrow;
      } on FerryApiException catch (error) {
        await journal.clearPending();
        throw _translate(error);
      }
    }

    final holdId = pending.holdId;
    if (holdId == null) {
      throw StateError('pending reservation has no hold id after hold');
    }
    try {
      final booking = await _withRetry(
        () => api.confirmHold(
          holdId: holdId,
          paymentToken: pending.paymentToken,
          idempotencyKey: pending.confirmIdempotencyKey,
        ),
      );
      await journal.clearPending();
      return booking;
    } on BookingOperationPendingException {
      rethrow;
    } on FerryApiException catch (error) {
      final translated = _translate(error);
      if (translated is HoldExpiredException) {
        await journal.clearPending();
        throw translated;
      }
      await _releaseBestEffort(holdId, pending.releaseIdempotencyKey);
      await journal.clearPending();
      throw translated;
    }
  }

  Future<void> _releaseBestEffort(String holdId, String key) async {
    try {
      await _withRetry(
        () => api.releaseHold(holdId: holdId, idempotencyKey: key),
      );
    } catch (_) {
      // The original confirm failure is more important than compensation noise.
    }
  }

  Future<Booking> cancel({
    required Booking booking,
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey ?? _idGenerator();
    try {
      return await _withRetry(
        () => api.cancelBooking(
          bookingId: booking.id,
          expectedVersion: booking.version,
          idempotencyKey: key,
        ),
      );
    } on BookingOperationPendingException {
      rethrow;
    } on FerryApiException catch (error) {
      throw _translate(error);
    }
  }
}
