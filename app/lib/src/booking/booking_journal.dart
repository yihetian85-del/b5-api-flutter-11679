library;

import 'dart:convert';
import 'dart:io';

class PendingReservation {
  const PendingReservation({
    required this.operationId,
    required this.sailingId,
    required this.seatClass,
    required this.seats,
    required this.expectedVersion,
    required this.holdIdempotencyKey,
    required this.confirmIdempotencyKey,
    required this.releaseIdempotencyKey,
    required this.paymentToken,
    required this.createdAt,
    this.holdId,
  });

  final String operationId;
  final String sailingId;
  final String seatClass;
  final int seats;
  final int expectedVersion;
  final String holdIdempotencyKey;
  final String confirmIdempotencyKey;
  final String releaseIdempotencyKey;
  final String paymentToken;
  final DateTime createdAt;
  final String? holdId;

  PendingReservation withHoldId(String value) => PendingReservation(
        operationId: operationId,
        sailingId: sailingId,
        seatClass: seatClass,
        seats: seats,
        expectedVersion: expectedVersion,
        holdIdempotencyKey: holdIdempotencyKey,
        confirmIdempotencyKey: confirmIdempotencyKey,
        releaseIdempotencyKey: releaseIdempotencyKey,
        paymentToken: paymentToken,
        createdAt: createdAt,
        holdId: value,
      );

  Map<String, dynamic> toJson() => {
        'operationId': operationId,
        'sailingId': sailingId,
        'seatClass': seatClass,
        'seats': seats,
        'expectedVersion': expectedVersion,
        'holdIdempotencyKey': holdIdempotencyKey,
        'confirmIdempotencyKey': confirmIdempotencyKey,
        'releaseIdempotencyKey': releaseIdempotencyKey,
        'paymentToken': paymentToken,
        'createdAt': createdAt.toIso8601String(),
        'holdId': holdId,
      };

  factory PendingReservation.fromJson(Map<String, dynamic> json) =>
      PendingReservation(
        operationId: json['operationId'] as String,
        sailingId: json['sailingId'] as String,
        seatClass: json['seatClass'] as String,
        seats: (json['seats'] as num).toInt(),
        expectedVersion: (json['expectedVersion'] as num).toInt(),
        holdIdempotencyKey: json['holdIdempotencyKey'] as String,
        confirmIdempotencyKey: json['confirmIdempotencyKey'] as String,
        releaseIdempotencyKey: json['releaseIdempotencyKey'] as String,
        paymentToken: json['paymentToken'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        holdId: json['holdId'] as String?,
      );
}

abstract class BookingJournal {
  Future<PendingReservation?> readPending();

  Future<void> writePending(PendingReservation reservation);

  Future<void> clearPending();
}

class MemoryBookingJournal implements BookingJournal {
  PendingReservation? _pending;

  @override
  Future<PendingReservation?> readPending() async => _pending;

  @override
  Future<void> writePending(PendingReservation reservation) async {
    _pending = reservation;
  }

  @override
  Future<void> clearPending() async {
    _pending = null;
  }
}

class FileBookingJournal implements BookingJournal {
  FileBookingJournal(Directory directory)
      : _file = File('${directory.path}${Platform.pathSeparator}pending_reservation.json');

  final File _file;

  @override
  Future<PendingReservation?> readPending() async {
    if (!_file.existsSync()) return null;
    try {
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is Map<String, dynamic>) {
        return PendingReservation.fromJson(decoded);
      }
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
    return null;
  }

  @override
  Future<void> writePending(PendingReservation reservation) async {
    await _file.parent.create(recursive: true);
    final temporary = File('${_file.path}.tmp');
    await temporary.writeAsString(jsonEncode(reservation.toJson()), flush: true);
    if (_file.existsSync()) await _file.delete();
    await temporary.rename(_file.path);
  }

  @override
  Future<void> clearPending() async {
    if (_file.existsSync()) await _file.delete();
  }
}
