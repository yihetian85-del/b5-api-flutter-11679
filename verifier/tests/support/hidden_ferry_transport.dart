import 'dart:async';
import 'dart:convert';

import 'package:qinglan_ferry/ferry_app.dart';

class HiddenFerryTransport implements FerryTransport {
  HiddenFerryTransport() {
    _seed();
  }

  final List<FerryRequest> requests = [];
  final Map<String, _Cached> _idempotency = {};
  final Map<String, Map<String, dynamic>> _sailings = {};
  final Map<String, Map<String, dynamic>> _bookings = {};
  final Map<String, Map<String, dynamic>> _holds = {};
  int _nextBooking = 100;

  bool offline = false;
  bool unauthorized = false;
  bool failNextHoldSailingChanged = false;
  bool failNextCancelConflict = false;
  bool failNextConfirmValidation = false;
  bool expireNextHold = false;
  bool rateLimitNextHold = false;
  int failNextHold503 = 0;
  int failNextConfirm503 = 0;
  int failNextCancel503 = 0;
  int failNextRelease503 = 0;
  bool loseNextConfirmResponse = false;
  Duration retryAfter = const Duration(seconds: 1);
  Future<void> Function(FerryRequest request)? beforeHandle;

  int get writeAttempts => requests
      .where((request) => request.method != 'GET')
      .length;

  void _seed() {
    final base = DateTime.utc(2026, 12, 28, 8);
    for (var index = 0; index < 12; index++) {
      final id = 'HID-FL-11679-${(index + 1).toString().padLeft(3, '0')}';
      final standardAvailable = 18 + index;
      final upperAvailable = 6 + index;
      _sailings[id] = {
        'id': id,
        'route': '青岚渡口 → 云栖屿（隐藏）',
        'vessel': '验潮${index + 1}号',
        'departsAt': base.add(Duration(minutes: index * 35)).toIso8601String(),
        'status': 'scheduled',
        'version': 2 + index,
        'lowestFareCents': 3900 + index * 100,
        'seatsAvailable': standardAvailable + upperAvailable,
        'seatClasses': [
          {
            'code': 'standard',
            'label': '普通舱',
            'fareCents': 3900 + index * 100,
            'seatsAvailable': standardAvailable,
          },
          {
            'code': 'upper',
            'label': '上层观景舱',
            'fareCents': 5900 + index * 100,
            'seatsAvailable': upperAvailable,
          },
        ],
      };
    }
    for (var index = 0; index < 8; index++) {
      final sailingId = 'HID-FL-11679-${(index + 1).toString().padLeft(3, '0')}';
      final sailing = _sailings[sailingId]!;
      final id = 'HID-BKG-11679-${(index + 1).toString().padLeft(3, '0')}';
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
        'ticketCode': 'HQL-HID-${index + 1}',
        'createdAt': DateTime.utc(2026, 12, 26, 8 + index).toIso8601String(),
        'cancelledAt': null,
      };
    }
  }

  @override
  Future<FerryResponse> send(FerryRequest request) async {
    requests.add(request);
    if (beforeHandle != null) await beforeHandle!(request);
    if (offline) throw const FerryTransportException('模拟断网');
    if (request.headers['x-api-key'] != 'b5-ferry-demo-11679') {
      return _error(401, 'unauthorized', '缺少或错误的 X-Api-Key');
    }
    if (unauthorized) {
      return _error(401, 'unauthorized', '联调凭据无效');
    }
    if (request.method == 'GET' && request.path == '/api/v1/sailings') {
      return _listSailings(request);
    }
    if (request.method == 'GET' && request.path.startsWith('/api/v1/sailings/')) {
      final id = Uri.decodeComponent(request.path.split('/').last);
      final sailing = _sailings[id];
      if (sailing == null) return _error(404, 'sailing_not_found', '班次不存在');
      return _json(200, {'sailing': _copy(sailing)});
    }
    if (request.method == 'GET' && request.path == '/api/v1/bookings') {
      return _listBookings(request);
    }
    if (request.method == 'POST' && request.path.endsWith('/holds')) {
      return _createHold(request);
    }
    if (request.method == 'POST' && request.path.endsWith('/confirm')) {
      return _confirmHold(request);
    }
    if (request.method == 'DELETE' && request.path.startsWith('/api/v1/holds/')) {
      return _releaseHold(request);
    }
    if (request.method == 'POST' && request.path.endsWith('/cancel')) {
      return _cancelBooking(request);
    }
    return _error(404, 'not_found', '接口不存在');
  }

  FerryResponse _listSailings(FerryRequest request) {
    final limit = int.tryParse(request.query['limit'] ?? '5') ?? 5;
    final offset = _offset(request.query['cursor']);
    final all = _sailings.values.toList()
      ..sort((a, b) => (a['departsAt'] as String).compareTo(b['departsAt'] as String));
    final page = all.skip(offset).take(limit).toList();
    final next = offset + limit < all.length ? 'offset:${offset + limit}' : null;
    return _json(200, {
      'items': page.map(_copy).toList(),
      'nextCursor': next,
      'total': all.length,
    });
  }

  FerryResponse _listBookings(FerryRequest request) {
    final limit = int.tryParse(request.query['limit'] ?? '5') ?? 5;
    final offset = _offset(request.query['cursor']);
    final all = _bookings.values.toList()
      ..sort((a, b) => (b['createdAt'] as String).compareTo(a['createdAt'] as String));
    final page = all.skip(offset).take(limit).toList();
    final next = offset + limit < all.length ? 'offset:${offset + limit}' : null;
    return _json(200, {
      'items': page.map(_copy).toList(),
      'nextCursor': next,
      'total': all.length,
    });
  }

  Future<FerryResponse> _createHold(FerryRequest request) async {
    if (failNextHold503 > 0) {
      failNextHold503 -= 1;
      return _error(503, 'service_unavailable', '模拟占座服务暂不可用');
    }
    if (rateLimitNextHold) {
      rateLimitNextHold = false;
      return _error(
        429,
        'rate_limited',
        '占座请求过于频繁',
        headers: {'retry-after': '${retryAfter.inSeconds}'},
      );
    }
    final idempotency = request.headers['idempotency-key'];
    if (idempotency != null) {
      final cached = _idempotency[_operationKey(request, idempotency)];
      if (cached != null) return cached.response;
    }
    if (failNextHoldSailingChanged) {
      failNextHoldSailingChanged = false;
      final sailingId = Uri.decodeComponent(request.path.split('/')[4]);
      final sailing = _copy(_sailings[sailingId]!);
      sailing['version'] = (sailing['version'] as int) + 1;
      _sailings[sailingId] = sailing;
      return _error(
        409,
        'sailing_changed',
        '班次余票或版本已变化',
        details: {'current': _copy(sailing)},
      );
    }
    final sailingId = Uri.decodeComponent(request.path.split('/')[4]);
    final sailing = _sailings[sailingId];
    if (sailing == null) return _error(404, 'sailing_not_found', '班次不存在');
    final body = request.body ?? const {};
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
    final classes = (sailing['seatClasses'] as List<dynamic>);
    Map<String, dynamic>? selected;
    for (final item in classes) {
      if (item['code'] == seatClass) selected = (item as Map).cast<String, dynamic>();
    }
    if (selected == null || seats < 1 || seats > 4 || seats > (selected['seatsAvailable'] as int)) {
      return _error(409, 'inventory_conflict', '余票不足', details: {'current': _copy(sailing)});
    }
    final holdId = 'HID-HOLD-11679-${_idempotency.length + 1}';
    final hold = {
      'id': holdId,
      'sailingId': sailingId,
      'seatClass': seatClass,
      'seatClassLabel': selected['label'],
      'seats': seats,
      'totalCents': (selected['fareCents'] as int) * seats,
      'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 5)).toIso8601String(),
    };
    _holds[holdId] = hold;
    final response = _json(201, {'hold': hold});
    if (idempotency != null) {
      _idempotency[_operationKey(request, idempotency)] = _Cached(response);
    }
    return response;
  }

  Future<FerryResponse> _confirmHold(FerryRequest request) async {
    if (failNextConfirm503 > 0) {
      failNextConfirm503 -= 1;
      return _error(503, 'service_unavailable', '模拟出票服务暂不可用');
    }
    final idempotency = request.headers['idempotency-key'];
    if (idempotency != null) {
      final cached = _idempotency[_operationKey(request, idempotency)];
      if (cached != null) return cached.response;
    }
    if (expireNextHold) {
      expireNextHold = false;
      return _error(410, 'hold_expired', '占座已过期');
    }
    if (failNextConfirmValidation) {
      failNextConfirmValidation = false;
      return _error(422, 'validation_error', '支付令牌校验失败');
    }
    final holdId = Uri.decodeComponent(request.path.split('/')[4]);
    final hold = _holds[holdId];
    if (hold == null) return _error(410, 'hold_expired', '占座不存在或已过期');
    final id = 'HID-BKG-11679-${_nextBooking++}';
    final sailing = _sailings[hold['sailingId']]!;
    final booking = {
      'id': id,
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
      'ticketCode': 'HQL-HID-$id',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'cancelledAt': null,
    };
    _bookings[id] = booking;
    _holds.remove(holdId);
    final response = _json(201, {'booking': _copy(booking)});
    if (idempotency != null) {
      _idempotency[_operationKey(request, idempotency)] = _Cached(response);
    }
    if (loseNextConfirmResponse) {
      loseNextConfirmResponse = false;
      return _error(503, 'service_unavailable', '模拟提交成功后响应丢失');
    }
    return response;
  }

  Future<FerryResponse> _releaseHold(FerryRequest request) async {
    if (failNextRelease503 > 0) {
      failNextRelease503 -= 1;
      return _error(503, 'service_unavailable', '模拟释放占座暂不可用');
    }
    final holdId = Uri.decodeComponent(request.path.split('/').last);
    _holds.remove(holdId);
    return _json(204, const {});
  }

  Future<FerryResponse> _cancelBooking(FerryRequest request) async {
    if (failNextCancel503 > 0) {
      failNextCancel503 -= 1;
      return _error(503, 'service_unavailable', '模拟退票服务暂不可用');
    }
    final idempotency = request.headers['idempotency-key'];
    if (idempotency != null) {
      final cached = _idempotency[_operationKey(request, idempotency)];
      if (cached != null) return cached.response;
    }
    final bookingId = Uri.decodeComponent(request.path.split('/')[4]);
    final booking = _bookings[bookingId];
    if (booking == null) return _error(404, 'booking_not_found', '船票不存在');
    if (failNextCancelConflict) {
      failNextCancelConflict = false;
      booking['version'] = (booking['version'] as int) + 1;
      return _error(
        409,
        'version_conflict',
        '船票版本冲突',
        details: {'current': _copy(booking)},
      );
    }
    final ifMatch = request.headers['if-match'];
    if (ifMatch == null) {
      return _error(428, 'precondition_required', '缺少 If-Match');
    }
    final expected = int.tryParse(ifMatch.replaceAll('"', ''));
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
    booking['cancelledAt'] = DateTime.now().toUtc().toIso8601String();
    final response = _json(200, {'booking': _copy(booking)});
    if (idempotency != null) {
      _idempotency[_operationKey(request, idempotency)] = _Cached(response);
    }
    return response;
  }

  String _operationKey(FerryRequest request, String idempotency) =>
      '${request.method} ${request.path} $idempotency ${jsonEncode(request.body ?? const {})}';

  int _offset(String? cursor) {
    if (cursor == null) return 0;
    final parts = cursor.split(':');
    if (parts.length != 2) return 0;
    return int.tryParse(parts[1]) ?? 0;
  }

  FerryResponse _json(int status, Map<String, dynamic> body) =>
      FerryResponse(statusCode: status, body: jsonEncode(body));

  FerryResponse _error(
    int status,
    String code,
    String message, {
    Map<String, dynamic> details = const {},
    Map<String, String> headers = const {},
  }) =>
      FerryResponse(
        statusCode: status,
        headers: headers,
        body: jsonEncode({
          'error': {
            'code': code,
            'message': message,
            'details': details,
          },
        }),
      );

  Map<String, dynamic> _copy(Map<String, dynamic> value) =>
      jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
}

class _Cached {
  _Cached(this.response);
  final FerryResponse response;
}
