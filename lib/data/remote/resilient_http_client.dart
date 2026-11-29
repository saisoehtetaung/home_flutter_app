import 'dart:async';
import 'dart:math';

import 'package:http/http.dart' as http;

/// HTTP client that applies per-request timeouts and limited retries.
///
/// Used by Supabase so blocked or high-latency networks fail fast instead of
/// hanging the app on startup or sync.
class ResilientHttpClient extends http.BaseClient {
  /// Creates a resilient client.
  ResilientHttpClient({
    http.Client? inner,
    this.timeout = const Duration(seconds: 20),
    this.maxRetries = 2,
  }) : _inner = inner ?? http.Client();

  final http.Client _inner;

  /// Maximum time to wait for a single attempt.
  final Duration timeout;

  /// Extra attempts after the first failure (GET/HEAD only).
  final int maxRetries;

  static const _retryableStatuses = {408, 429, 500, 502, 503, 504};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final canRetry = request.method == 'GET' || request.method == 'HEAD';
    final attempts = canRetry ? maxRetries + 1 : 1;
    Object? lastError;

    for (var attempt = 0; attempt < attempts; attempt++) {
      final attemptRequest = await _cloneRequest(request);
      try {
        final response = await _inner.send(attemptRequest).timeout(timeout);
        if (!canRetry ||
            attempt == attempts - 1 ||
            !_retryableStatuses.contains(response.statusCode)) {
          return response;
        }
        // Drain body so the connection can be reused, then retry.
        await response.stream.drain<void>();
        await _backoff(attempt);
      } on TimeoutException catch (error) {
        lastError = error;
        if (attempt == attempts - 1) {
          throw http.ClientException(
            'Request timed out after ${timeout.inSeconds}s: ${request.url}',
            request.url,
          );
        }
        await _backoff(attempt);
      } on http.ClientException catch (error) {
        lastError = error;
        if (attempt == attempts - 1) {
          rethrow;
        }
        await _backoff(attempt);
      }
    }

    throw lastError ??
        http.ClientException('Request failed: ${request.url}', request.url);
  }

  @override
  void close() {
    _inner.close();
  }

  Future<void> _backoff(int attempt) {
    final millis = min(2000, 300 * (1 << attempt));
    return Future<void>.delayed(Duration(milliseconds: millis));
  }

  /// Clones [request] so retries can re-send the same body.
  Future<http.BaseRequest> _cloneRequest(http.BaseRequest request) async {
    if (request is! http.Request) {
      // Streamed/multipart bodies cannot be safely retried; send once.
      return request;
    }

    final clone = http.Request(request.method, request.url)
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection
      ..bodyBytes = request.bodyBytes;
    clone.headers.addAll(request.headers);
    return clone;
  }
}
