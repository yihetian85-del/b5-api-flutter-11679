library;

class RetryPolicy {
  const RetryPolicy({
    this.maxAttempts = 3,
    this.baseDelay = const Duration(milliseconds: 200),
    this.maxDelay = const Duration(seconds: 2),
  });

  final int maxAttempts;
  final Duration baseDelay;
  final Duration maxDelay;

  Duration delayFor(int failedAttempt, Duration? retryAfter) {
    if (retryAfter != null && retryAfter > Duration.zero) return retryAfter;
    final exponent = failedAttempt < 1 ? 0 : failedAttempt - 1;
    final raw = baseDelay * (1 << exponent);
    return raw > maxDelay ? maxDelay : raw;
  }
}
