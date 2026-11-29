import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiError implements Exception {
  const ApiError(
    this.message, {
    this.code,
    this.status = 0,
    this.fields = const {},
  });
  final String message;
  final String? code;
  final int status;
  final Map<String, String> fields;
  @override
  String toString() => message;
}

class ApiClient {
  ApiClient(this.baseUri, {this.token, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final Uri baseUri;
  String? token;
  void Function()? onSessionExpired;
  final http.Client _http;
  static const _timeout = Duration(seconds: 12);

  Uri _uri(String path, [Map<String, String>? query]) => baseUri.replace(
    path: [
      ...baseUri.pathSegments.where((part) => part.isNotEmpty),
      ...path.split('/').where((part) => part.isNotEmpty),
    ].join('/'),
    queryParameters: query,
  );

  Map<String, String> _headersFor(String? session) => {
    'content-type': 'application/json',
    if (session != null && session.isNotEmpty)
      'authorization': 'Bearer $session',
  };

  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) =>
      _send((headers) => _http.get(_uri(path, query), headers: headers));

  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, Object?> body = const {},
  ]) => _send(
    (headers) =>
        _http.post(_uri(path), headers: headers, body: jsonEncode(body)),
  );

  Future<void> delete(String path) async {
    await _send((headers) => _http.delete(_uri(path), headers: headers));
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function(Map<String, String> headers) request,
  ) async {
    final session = token;
    final headers = _headersFor(session);
    final http.Response response;
    try {
      response = await request(headers).timeout(_timeout);
    } on TimeoutException {
      throw const ApiError(
        'The PherkCoffee API took too long to respond. Try again.',
        code: 'API_TIMEOUT',
      );
    } on http.ClientException {
      throw const ApiError(
        'Could not reach the PherkCoffee API. Check that the API server is running and reachable.',
        code: 'API_UNREACHABLE',
      );
    }
    if (response.statusCode == 401 &&
        session != null &&
        session.isNotEmpty &&
        token == session) {
      token = null;
      onSessionExpired?.call();
    }
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> data = const {};
    if (response.body.isNotEmpty) {
      try {
        data = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        throw ApiError(
          'The server returned an unreadable response.',
          status: response.statusCode,
        );
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = data['error'] as Map<String, dynamic>?;
      final rawFields = error?['fields'] as Map<String, dynamic>?;
      final message = error?['message'] as String?;
      throw ApiError(
        message ??
            (response.statusCode >= 500
                ? 'The server could not complete the request. Try again.'
                : 'Request failed (${response.statusCode}).'),
        code: error?['code'] as String?,
        status: response.statusCode,
        fields:
            rawFields?.map((key, value) => MapEntry(key, value.toString())) ??
            const {},
      );
    }
    return data;
  }
}
