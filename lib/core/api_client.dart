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
  final http.Client _http;

  Uri _uri(String path) => baseUri.replace(
    path: [
      ...baseUri.pathSegments.where((part) => part.isNotEmpty),
      ...path.split('/').where((part) => part.isNotEmpty),
    ].join('/'),
  );

  Map<String, String> get _headers => {
    'content-type': 'application/json',
    if (token != null && token!.isNotEmpty) 'authorization': 'Bearer $token',
  };

  Future<Map<String, dynamic>> get(String path) async =>
      _decode(await _http.get(_uri(path), headers: _headers));

  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, Object?> body = const {},
  ]) async => _decode(
    await _http.post(_uri(path), headers: _headers, body: jsonEncode(body)),
  );

  Future<Map<String, dynamic>> put(
    String path, [
    Map<String, Object?> body = const {},
  ]) async => _decode(
    await _http.put(_uri(path), headers: _headers, body: jsonEncode(body)),
  );

  Future<void> delete(String path) async {
    final response = await _http.delete(_uri(path), headers: _headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _decode(response);
    }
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
      throw ApiError(
        error?['message'] as String? ??
            'Request failed (${response.statusCode}).',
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
