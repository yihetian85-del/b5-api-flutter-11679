library;

import 'dart:convert';

import 'api_exception.dart';
import 'ferry_transport.dart';
import '../models/ferry_models.dart';

abstract class FerryApi {
  Future<SailingPage> fetchSailings({String? cursor, int limit = 5});

  Future<Sailing> fetchSailing(String sailingId);

  Future<BookingPage> fetchBookings({String? cursor, int limit = 5});

  Future<Hold> createHold({
    required String sailingId,
    required String seatClass,
    required int seats,
    required int expectedVersion,
    required String idempotencyKey,
  });

  Future<Booking> confirmHold({
    required String holdId,
    required String paymentToken,
    required String idempotencyKey,
  });

  Future<void> releaseHold({
    required String holdId,
    required String idempotencyKey,
  });

  Future<Booking> cancelBooking({
    required String bookingId,
    required int expectedVersion,
    required String idempotencyKey,
  });
}

class HttpFerryApi implements FerryApi {
  HttpFerryApi({
    required this.transport,
    this.apiKey = 'b5-ferry-demo-11679',
  });

  final FerryTransport transport;
  final String apiKey;

  Map<String, String> _headers({String? idempotencyKey, int? expectedVersion}) {
    return {
      'accept': 'application/json',
      'x-api-key': apiKey,
      if (idempotencyKey != null) 'idempotency-key': idempotencyKey,
      if (expectedVersion != null) 'if-match': '"$expectedVersion"',
    };
  }

  Future<FerryResponse> _send(FerryRequest request) async {
    try {
      final response = await transport.send(request);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      throw _decodeError(response);
    } on FerryTransportException catch (error) {
      throw FerryApiException(
        code: error.timeout ? 'timeout' : 'network_error',
        message: error.message,
      );
    }
  }

  FerryApiException _decodeError(FerryResponse response) {
    final retryAfterText = response.header('retry-after');
    final retryAfter = retryAfterText == null ? null : int.tryParse(retryAfterText.trim());
    Map<String, dynamic> envelope = const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) envelope = decoded;
    } on FormatException {
      // Keep the generic envelope below.
    }
    final error = envelope['error'];
    if (error is Map<String, dynamic>) {
      return FerryApiException(
        code: (error['code'] as String?) ?? 'http_error',
        message: (error['message'] as String?) ?? '请求失败',
        statusCode: response.statusCode,
        details: (error['details'] as Map?)?.cast<String, dynamic>() ?? const {},
        retryAfter: retryAfter == null ? null : Duration(seconds: retryAfter),
      );
    }
    return FerryApiException(
      code: 'http_error',
      message: 'HTTP ${response.statusCode}',
      statusCode: response.statusCode,
      retryAfter: retryAfter == null ? null : Duration(seconds: retryAfter),
    );
  }

  Map<String, dynamic> _json(FerryResponse response) {
    final text = response.body.trim();
    if (text.isEmpty) return const {};
    final decoded = jsonDecode(text);
    if (decoded is Map<String, dynamic>) return decoded;
    throw FormatException('Expected a JSON object, got $decoded');
  }

  @override
  Future<SailingPage> fetchSailings({String? cursor, int limit = 5}) async {
    final response = await _send(FerryRequest(
      method: 'GET',
      path: '/api/v1/sailings',
      query: {
        'limit': '$limit',
        if (cursor != null) 'cursor': cursor,
      },
      headers: _headers(),
    ));
    return SailingPage.fromJson(_json(response));
  }

  @override
  Future<Sailing> fetchSailing(String sailingId) async {
    final response = await _send(FerryRequest(
      method: 'GET',
      path: '/api/v1/sailings/${Uri.encodeComponent(sailingId)}',
      headers: _headers(),
    ));
    final json = _json(response);
    return Sailing.fromJson((json['sailing'] as Map).cast<String, dynamic>());
  }

  @override
  Future<BookingPage> fetchBookings({String? cursor, int limit = 5}) async {
    final response = await _send(FerryRequest(
      method: 'GET',
      path: '/api/v1/bookings',
      query: {
        'limit': '$limit',
        if (cursor != null) 'cursor': cursor,
      },
      headers: _headers(),
    ));
    return BookingPage.fromJson(_json(response));
  }

  @override
  Future<Hold> createHold({
    required String sailingId,
    required String seatClass,
    required int seats,
    required int expectedVersion,
    required String idempotencyKey,
  }) async {
    final response = await _send(FerryRequest(
      method: 'POST',
      path: '/api/v1/sailings/${Uri.encodeComponent(sailingId)}/holds',
      headers: _headers(idempotencyKey: idempotencyKey),
      body: {
        'seatClass': seatClass,
        'seats': seats,
        'expectedVersion': expectedVersion,
      },
    ));
    final json = _json(response);
    return Hold.fromJson((json['hold'] as Map).cast<String, dynamic>());
  }

  @override
  Future<Booking> confirmHold({
    required String holdId,
    required String paymentToken,
    required String idempotencyKey,
  }) async {
    final response = await _send(FerryRequest(
      method: 'POST',
      path: '/api/v1/holds/${Uri.encodeComponent(holdId)}/confirm',
      headers: _headers(idempotencyKey: idempotencyKey),
      body: {'paymentToken': paymentToken},
    ));
    final json = _json(response);
    return Booking.fromJson((json['booking'] as Map).cast<String, dynamic>());
  }

  @override
  Future<void> releaseHold({
    required String holdId,
    required String idempotencyKey,
  }) async {
    await _send(FerryRequest(
      method: 'DELETE',
      path: '/api/v1/holds/${Uri.encodeComponent(holdId)}',
      headers: _headers(idempotencyKey: idempotencyKey),
    ));
  }

  @override
  Future<Booking> cancelBooking({
    required String bookingId,
    required int expectedVersion,
    required String idempotencyKey,
  }) async {
    final response = await _send(FerryRequest(
      method: 'POST',
      path: '/api/v1/bookings/${Uri.encodeComponent(bookingId)}/cancel',
      headers: _headers(
        idempotencyKey: idempotencyKey,
        expectedVersion: expectedVersion,
      ),
    ));
    final json = _json(response);
    return Booking.fromJson((json['booking'] as Map).cast<String, dynamic>());
  }
}
