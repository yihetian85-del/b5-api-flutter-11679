library;

class FerryApiException implements Exception {
  const FerryApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.details = const <String, dynamic>{},
    this.retryAfter,
  });

  final String code;
  final String message;
  final int? statusCode;
  final Map<String, dynamic> details;
  final Duration? retryAfter;

  bool get isTransient {
    final status = statusCode;
    if (status == null) return true;
    return status == 429 || status >= 500;
  }

  @override
  String toString() => 'FerryApiException($code, $statusCode): $message';
}

class FerryTransportException implements Exception {
  const FerryTransportException(this.message, {this.timeout = false});

  final String message;
  final bool timeout;

  @override
  String toString() => 'FerryTransportException: $message';
}
