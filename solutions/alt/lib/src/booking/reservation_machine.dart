library;

import '../api/api_exception.dart';
import '../api/ferry_api.dart';
import '../models/ferry_models.dart';
import 'booking_journal.dart';
import 'retry_policy.dart';

class RetryExhaustedException implements Exception {
  const RetryExhaustedException(this.cause);
  final FerryApiException cause;
}

/// The alternative implementation coordinates a reservation as an explicit
/// phase machine instead of following the reference's straight-line procedure.
/// The public facade still implements the same [BookingCoordinator] contract.
class RetryExecutor {
  RetryExecutor({
    required this.policy,
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep;

  final RetryPolicy policy;
  final Future<void> Function(Duration)? _sleep;

  Future<T> execute<T>(Future<T> Function() command) async {
    FerryApiException? last;
    final total = policy.maxAttempts < 1 ? 1 : policy.maxAttempts;
    for (var attempt = 1; attempt <= total; attempt++) {
      try {
        return await command();
      } on FerryApiException catch (error) {
        if (!error.isTransient) rethrow;
        last = error;
        if (attempt == total) break;
        final delay = policy.delayFor(attempt, error.retryAfter);
        if (delay > Duration.zero) {
          if (_sleep != null) {
            await _sleep(delay);
          } else {
            await Future<void>.delayed(delay);
          }
        }
      }
    }
    throw RetryExhaustedException(last!);
  }
}

enum ReservationPhase { holding, confirming }

class ReservationMachine {
  ReservationMachine({
    required this.api,
    required this.journal,
    required this.executor,
    required this.translate,
    required this.release,
  });

  final FerryApi api;
  final BookingJournal journal;
  final RetryExecutor executor;
  final Exception Function(FerryApiException) translate;
  final Future<void> Function(String holdId, String key) release;

  ReservationPhase phaseFor(PendingReservation pending) =>
      pending.holdId == null
          ? ReservationPhase.holding
          : ReservationPhase.confirming;

  Future<Booking> drive(PendingReservation initial) async {
    var pending = initial;
    while (true) {
      switch (phaseFor(pending)) {
        case ReservationPhase.holding:
          try {
            final hold = await executor.execute(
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
            continue;
          } on RetryExhaustedException {
            rethrow;
          } on FerryApiException catch (error) {
            await journal.clearPending();
            throw translate(error);
          }
        case ReservationPhase.confirming:
          final holdId = pending.holdId!;
          try {
            final booking = await executor.execute(
              () => api.confirmHold(
                holdId: holdId,
                paymentToken: pending.paymentToken,
                idempotencyKey: pending.confirmIdempotencyKey,
              ),
            );
            await journal.clearPending();
            return booking;
          } on RetryExhaustedException {
            rethrow;
          } on FerryApiException catch (error) {
            final translated = translate(error);
            if (error.code == 'hold_expired' || error.code == 'hold_not_open') {
              await journal.clearPending();
              throw translated;
            }
            await release(holdId, pending.releaseIdempotencyKey);
            await journal.clearPending();
            throw translated;
          }
      }
    }
  }
}
