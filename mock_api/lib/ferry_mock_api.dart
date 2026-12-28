library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

const String mockApiKey = 'b5-ferry-demo-11679';

class FerryMockApi {
  FerryMockApi({
    DateTime Function()? now,
    this.holdTtl = const Duration(minutes: 5),
  }) : _now = now ?? (() => DateTime.now().toUtc()) {
    _seed();
  }

  final DateTime Function() _now;
  final Duration holdTtl;
  final Map<String, Map<String, dynamic>> _sailings = {};
  final Map<String, Map<String, dynamic>> _bookings = {};
  final Map<String, Map<String, dynamic>> _holds = {};
  final Map<String, _CachedResponse> _idempotency = {};
  int _nextBooking = 100;
  HttpServer? _server;

  Future<HttpServer> bind({String host = '127.0.0.1', int port = 8788}) async {
    final server = await HttpServer.bind(host, port);
    _server = server;
    server.listen(_handle);
    return server;
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }

  void _seed() {
    final base = DateTime.utc(2026, 12, 28, 8);
    for (var index = 0; index < 8; index++) {
      final id = 'SAIL-11679-${(index + 1).toString().padLeft(3, '0')}';
      final standardAvailable = 18 + index;
      final upperAvailable = 6 + index;
      _sailings[id] = {
        'id': id,
        'route': '青岚渡口 → 云栖屿',
        'vessel': '青岚${index + 1}号',
        'departsAt': base.add(Duration(minutes: index * 35)).toIso8601String(),
        'status': 'scheduled',
        'version': 1,
        'lowestFareCents': 3800,
        'seatsAvailable': standardAvailable + upperAvailable,
        'seatClasses': [
          {
            'code': 'standard',
            'label': '普通舱',
            'fareCents': 3800,
            'seatsAvailable': standardAvailable,
          },
          {
            'code': 'upper',
            'label': '上层观景舱',
            'fareCents': 5600,
            'seatsAvailable': upperAvailable,
          },
        ],
      };
    }
    for (var index = 0; index < 3; index++) {
      final sailingId = 'SAIL-11679-${(index + 1).toString().padLeft(3, '0')}';
      final sailing = _sailings[sailingId]!;
      final id = 'BKG-11679-${(index + 1).toString().padLeft(3, '0')}';
      _bookings[id] = {
        'id': id,
        'sailingId': sailingId,
        'route': sailing['route'],
        'vessel': sailing['vessel'],
        'departsAt': sailing['departsAt'],
        'seatClass': 'standard',
        'seatClassLabel': '普通舱',
        'seats': 1,
        'totalCents': 3800,
        'status': 'confirmed',
        'version': 1,
        'ticketCode': 'QL-11679-${index + 1}',
        'createdAt': DateTime.utc(2026, 12, 27, 8 + index).toIso8601String(),
        'cancelledAt': null,
      };
    }
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      final body = await utf8.decoder.bind(request).join();
      final response = _route(request, body);
      request.response.statusCode = response.statusCode;
      response.headers.forEach((name, value) {
        request.response.headers.set(name, value);
      });
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(response.body));
      await request.response.close();
    } catch (error) {
      request.response.statusCode = 500;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'error': {'code': 'internal_error', 'message': '$error', 'details': {}},
      }));
      await request.response.close();
    }
  }

  _Response _route(HttpRequest request, String bodyText) {
    if (request.uri.path == '/health' && request.method == 'GET') {
      return _Response(200, {'ok': true, 'service': 'qinglan-ferry-mock'});
    }
    if (request.headers.value('x-api-key') != mockApiKey) {
      return _error(401, 'unauthorized', '缺少或错误的 X-Api-Key');
    }
    final path = request.uri.path;
    final query = request.uri.queryParameters;
    if (request.method == 'GET' && path == '/api/v1/sailings') {
      return _listSailings(query);
    }
    if (request.method == 'GET' && path.startsWith('/api/v1/sailings/')) {
      final id = Uri.decodeComponent(path.substring('/api/v1/sailings/'.length));
      final sailing = _sailings[id];
      if (sailing == null) return _error(404, 'sailing_not_found', '班次不存在');
      return _Response(200, {'sailing': _copy(sailing)});
    }
    if (request.method == 'GET' && path == '/api/v1/bookings') {
      return _listBookings(query);
    }
    if (request.method == 'POST' && path.endsWith('/holds')) {
      return _createHold(request, bodyText);
    }
    if (request.method == 'POST' && path.endsWith('/confirm')) {
      return _confirmHold(request, bodyText);
    }
    if (request.method == 'DELETE' && path.startsWith('/api/v1/holds/')) {
      return _releaseHold(request);
    }
    if (request.method == 'POST' && path.endsWith('/cancel')) {
      return _cancelBooking(request);
    }
    return _error(404, 'not_found', '接口不存在');
  }

  _Response _listSailings(Map<String, String> query) {
    final limit = int.tryParse(query['limit'] ?? '5') ?? 5;
    final offset = _offset(query['cursor']);
    final all = _sailings.values.toList()
      ..sort((a, b) => (a['departsAt'] as String).compareTo(b['departsAt'] as String));
    final page = all.skip(offset).take(limit).toList();
    final next = offset + limit < all.length ? 'offset:${offset + limit}' : null;
    return _Response(200, {
      'items': page.map(_copy).toList(),
      'nextCursor': next,
      'total': all.length,
    });
  }

  _Response _listBookings(Map<String, String> query) {
    final limit = int.tryParse(query['limit'] ?? '5') ?? 5;
    final offset = _offset(query['cursor']);
    final all = _bookings.values.toList()
      ..sort((a, b) => (b['createdAt'] as String).compareTo(a['createdAt'] as String));
    final page = all.skip(offset).take(limit).toList();
    final next = offset + limit < all.length ? 'offset:${offset + limit}' : null;
    return _Response(200, {
      'items': page.map(_copy).toList(),
      'nextCursor': next,
      'total': all.length,
    });
  }

  _Response _createHold(HttpRequest request, String bodyText) {
    final key = request.headers.value('idempotency-key');
    if (key == null || key.isEmpty) {
      return _error(428, 'idempotency_key_required', '写请求缺少 Idempotency-Key');
    }
    final operation = '${request.method} ${request.uri.path} $key $bodyText';
    final cached = _idempotency[operation];
    if (cached != null) return cached.response;
    final id = Uri.decodeComponent(request.uri.pathSegments[3]);
    final sailing = _sailings[id];
    if (sailing == null) return _error(404, 'sailing_not_found', '班次不存在');
    final body = _bodyMap(bodyText);
    final seatClass = body['seatClass'] as String?;
    final seats = (body['seats'] as num?)?.toInt() ?? 0;
    final expectedVersion = (body['expectedVersion'] as num?)?.toInt();
    if (expectedVersion != sailing['version']) {
      return _error(
        409,
        'sailing_changed',
        '班次版本已变化',
        details: {'current': _copy(sailing)},
      );
    }
    final selected = _seatClass(sailing, seatClass);
    if (selected == null || seats < 1 || seats > 4 || seats > (selected['seatsAvailable'] as int)) {
      return _error(
        409,
        'inventory_conflict',
        '余票不足',
        details: {'current': _copy(sailing)},
      );
    }
    final holdId = 'HOLD-11679-${_holds.length + 1}';
    final hold = {
      'id': holdId,
      'sailingId': id,
      'seatClass': seatClass,
      'seatClassLabel': selected['label'],
      'seats': seats,
      'totalCents': (selected['fareCents'] as int) * seats,
      'expiresAt': _now().add(holdTtl).toIso8601String(),
    };
    _holds[holdId] = {
      ...hold,
      'expiresAtMs': _now().add(holdTtl).millisecondsSinceEpoch,
    };
    final response = _Response(201, {'hold': hold});
    _idempotency[operation] = _CachedResponse(response);
    return response;
  }

  _Response _confirmHold(HttpRequest request, String bodyText) {
    final key = request.headers.value('idempotency-key');
    if (key == null || key.isEmpty) {
      return _error(428, 'idempotency_key_required', '写请求缺少 Idempotency-Key');
    }
    final operation = '${request.method} ${request.uri.path} $key $bodyText';
    final cached = _idempotency[operation];
    if (cached != null) return cached.response;
    final holdId = Uri.decodeComponent(request.uri.pathSegments[3]);
    final hold = _holds[holdId];
    if (hold == null) return _error(410, 'hold_expired', '占座不存在或已过期');
    final expiresAt = hold['expiresAtMs'] as int;
    if (_now().millisecondsSinceEpoch >= expiresAt) {
      _holds.remove(holdId);
      return _error(410, 'hold_expired', '占座已过期');
    }
    final bookingId = 'BKG-11679-${_nextBooking++}';
    final sailing = _sailings[hold['sailingId']]!;
    final selected = _seatClass(sailing, hold['seatClass'] as String);
    if (selected == null || (selected['seatsAvailable'] as int) < (hold['seats'] as int)) {
      return _error(
        409,
        'inventory_conflict',
        '余票不足',
        details: {'current': _copy(sailing)},
      );
    }
    selected['seatsAvailable'] = (selected['seatsAvailable'] as int) - (hold['seats'] as int);
    sailing['seatsAvailable'] = (sailing['seatsAvailable'] as int) - (hold['seats'] as int);
    sailing['version'] = (sailing['version'] as int) + 1;
    final booking = {
      'id': bookingId,
      'sailingId': hold['sailingId'],
      'route': sailing['route'],
      'vessel': sailing['vessel'],
      'departsAt': sailing['departsAt'],
      'seatClass': hold['seatClass'],
      'seatClassLabel': hold['seatClassLabel'],
      'seats': hold['seats'],
      'totalCents': hold['totalCents'],
      'status': 'confirmed',
      'version': 1,
      'ticketCode': 'QL-11679-$bookingId',
      'createdAt': _now().toIso8601String(),
      'cancelledAt': null,
    };
    _bookings[bookingId] = booking;
    _holds.remove(holdId);
    final response = _Response(201, {'booking': _copy(booking)});
    _idempotency[operation] = _CachedResponse(response);
    return response;
  }

  _Response _releaseHold(HttpRequest request) {
    final key = request.headers.value('idempotency-key');
    if (key == null || key.isEmpty) {
      return _error(428, 'idempotency_key_required', '写请求缺少 Idempotency-Key');
    }
    final operation = '${request.method} ${request.uri.path} $key';
    final cached = _idempotency[operation];
    if (cached != null) return cached.response;
    final holdId = Uri.decodeComponent(request.uri.pathSegments[3]);
    _holds.remove(holdId);
    final response = _Response(204, const {});
    _idempotency[operation] = _CachedResponse(response);
    return response;
  }

  _Response _cancelBooking(HttpRequest request) {
    final key = request.headers.value('idempotency-key');
    if (key == null || key.isEmpty) {
      return _error(428, 'idempotency_key_required', '写请求缺少 Idempotency-Key');
    }
    final operation = '${request.method} ${request.uri.path} $key';
    final cached = _idempotency[operation];
    if (cached != null) return cached.response;
    final ifMatch = request.headers.value('if-match');
    if (ifMatch == null) {
      return _error(428, 'precondition_required', '写请求缺少 If-Match');
    }
    final expected = int.tryParse(ifMatch.replaceAll('"', ''));
    final bookingId = Uri.decodeComponent(request.uri.pathSegments[3]);
    final booking = _bookings[bookingId];
    if (booking == null) return _error(404, 'booking_not_found', '船票不存在');
    if (expected != booking['version']) {
      return _error(
        409,
        'version_conflict',
        '船票版本冲突',
        details: {'current': _copy(booking)},
      );
    }
    if (booking['status'] == 'cancelled') {
      return _error(
        409,
        'already_cancelled',
        '船票已退',
        details: {'current': _copy(booking)},
      );
    }
    booking['status'] = 'cancelled';
    booking['version'] = (booking['version'] as int) + 1;
    booking['cancelledAt'] = _now().toIso8601String();
    final sailing = _sailings[booking['sailingId']]!;
    final selected = _seatClass(sailing, booking['seatClass'] as String);
    if (selected != null) {
      selected['seatsAvailable'] =
          (selected['seatsAvailable'] as int) + (booking['seats'] as int);
      sailing['seatsAvailable'] =
          (sailing['seatsAvailable'] as int) + (booking['seats'] as int);
    }
    final response = _Response(200, {'booking': _copy(booking)});
    _idempotency[operation] = _CachedResponse(response);
    return response;
  }

  Map<String, dynamic>? _seatClass(Map<String, dynamic> sailing, String? code) {
    for (final item in (sailing['seatClasses'] as List<dynamic>)) {
      if ((item as Map)['code'] == code) return item.cast<String, dynamic>();
    }
    return null;
  }

  Map<String, dynamic> _bodyMap(String text) {
    if (text.trim().isEmpty) return const {};
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  int _offset(String? cursor) {
    if (cursor == null) return 0;
    final parts = cursor.split(':');
    if (parts.length != 2) return 0;
    return int.tryParse(parts[1]) ?? 0;
  }

  Map<String, dynamic> _copy(Map<String, dynamic> value) =>
      jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

  _Response _error(
    int status,
    String code,
    String message, {
    Map<String, dynamic> details = const {},
  }) =>
      _Response(status, {
        'error': {'code': code, 'message': message, 'details': details},
      });
}

class _Response {
  _Response(this.statusCode, this.body, {this.headers = const {}});
  final int statusCode;
  final Map<String, dynamic> body;
  final Map<String, String> headers;
}

class _CachedResponse {
  _CachedResponse(this.response);
  final _Response response;
}
