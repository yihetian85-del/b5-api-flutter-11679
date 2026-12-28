import 'dart:convert';
import 'dart:io';

import '../lib/ferry_mock_api.dart';

Future<void> main() async {
  final api = FerryMockApi();
  final server = await api.bind(host: '127.0.0.1', port: 0);
  final base = 'http://127.0.0.1:${server.port}';
  final client = HttpClient();
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    final req = await client.openUrl(method, Uri.parse('$base$path'));
    headers?.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final response = await req.close();
    final text = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('$method $path -> ${response.statusCode} $text');
    }
    return text.isEmpty ? const {} : jsonDecode(text) as Map<String, dynamic>;
  }

  final health = await request('GET', '/health');
  if (health['ok'] != true) throw StateError('health check failed');
  final key = {'x-api-key': mockApiKey};
  final page1 = await request('GET', '/api/v1/sailings?limit=5', headers: key);
  if ((page1['items'] as List).length != 5 || page1['nextCursor'] == null) {
    throw StateError('sailing pagination failed');
  }
  final detail = await request('GET', '/api/v1/sailings/SAIL-11679-001', headers: key);
  final sailing = detail['sailing'] as Map<String, dynamic>;
  final held = await request(
    'POST',
    '/api/v1/sailings/SAIL-11679-001/holds',
    headers: {...key, 'idempotency-key': 'self-check-hold'},
    body: {'seatClass': 'standard', 'seats': 2, 'expectedVersion': sailing['version']},
  );
  final hold = held['hold'] as Map<String, dynamic>;
  final confirmed = await request(
    'POST',
    '/api/v1/holds/${hold['id']}/confirm',
    headers: {...key, 'idempotency-key': 'self-check-confirm'},
    body: {'paymentToken': 'demo-pay-self-check'},
  );
  final booking = confirmed['booking'] as Map<String, dynamic>;
  final cancelled = await request(
    'POST',
    '/api/v1/bookings/${booking['id']}/cancel',
    headers: {
      ...key,
      'idempotency-key': 'self-check-cancel',
      'if-match': '"${booking['version']}"',
    },
  );
  if ((cancelled['booking'] as Map)['status'] != 'cancelled') {
    throw StateError('cancel failed');
  }
  client.close();
  await api.close();
  stdout.writeln('mock API self-check passed');
}
