library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'api_exception.dart';

class FerryRequest {
  FerryRequest({
    required this.method,
    required this.path,
    Map<String, String>? query,
    Map<String, String>? headers,
    this.body,
  })  : query = Map.unmodifiable(query ?? const <String, String>{}),
        headers = Map.unmodifiable(headers ?? const <String, String>{});

  final String method;
  final String path;
  final Map<String, String> query;
  final Map<String, String> headers;
  final Map<String, dynamic>? body;
}

class FerryResponse {
  FerryResponse({
    required this.statusCode,
    required this.body,
    Map<String, String>? headers,
  }) : headers = Map.unmodifiable(headers ?? const <String, String>{});

  final int statusCode;
  final String body;
  final Map<String, String> headers;

  String? header(String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }
}

abstract class FerryTransport {
  Future<FerryResponse> send(FerryRequest request);
}

class HttpFerryTransport implements FerryTransport {
  HttpFerryTransport({
    required String baseUrl,
    HttpClient? client,
    this.timeout = const Duration(seconds: 15),
  })  : _baseUri = Uri.parse(baseUrl),
        _client = client ?? HttpClient();

  final Uri _baseUri;
  final HttpClient _client;
  final Duration timeout;

  @override
  Future<FerryResponse> send(FerryRequest request) async {
    try {
      final uri = _baseUri.replace(
        path: '${_baseUri.path}${request.path}',
        queryParameters: request.query.isEmpty ? null : request.query,
      );
      final httpRequest = await _client.openUrl(request.method, uri).timeout(timeout);
      request.headers.forEach(httpRequest.headers.set);
      httpRequest.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (request.body != null) {
        httpRequest.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
        httpRequest.write(jsonEncode(request.body));
      }
      final response = await httpRequest.close().timeout(timeout);
      final body = await utf8.decoder.bind(response).join().timeout(timeout);
      final headers = <String, String>{};
      response.headers.forEach((name, values) {
        headers[name.toLowerCase()] = values.join(',');
      });
      return FerryResponse(
        statusCode: response.statusCode,
        body: body,
        headers: headers,
      );
    } on TimeoutException {
      throw const FerryTransportException('请求超时', timeout: true);
    } on SocketException catch (error) {
      throw FerryTransportException('网络不可用: ${error.message}');
    } on HttpException catch (error) {
      throw FerryTransportException('HTTP 请求失败: ${error.message}');
    } on HandshakeException catch (error) {
      throw FerryTransportException('TLS 握手失败: ${error.message}');
    }
  }
}
