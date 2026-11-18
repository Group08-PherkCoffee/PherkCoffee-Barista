import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/reward.dart';

abstract interface class RewardRepository {
  Future<List<Reward>> getRewards(int cafeId);

  Future<Reward> createReward(
    int cafeId, {
    required String name,
    String? description,
    required int pointsCost,
  });

  Future<Reward> updateReward(int cafeId, int rewardId, Map<String, Object?> changes);
}

class RewardApiException implements Exception {
  const RewardApiException(this.message, {this.code, this.fields = const {}});

  final String message;
  final String? code;
  final Map<String, String> fields;

  @override
  String toString() => message;
}

class HttpRewardRepository implements RewardRepository {
  HttpRewardRepository({
    required this.baseUri,
    required this.sessionToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final Uri baseUri;
  final String sessionToken;
  final http.Client _client;

  Map<String, String> get _headers => {
        'content-type': 'application/json',
        if (sessionToken.isNotEmpty) 'authorization': 'Bearer $sessionToken',
      };

  Uri _rewardsUri(int cafeId, [int? rewardId]) => baseUri.replace(
        path: [
          ...baseUri.pathSegments.where((segment) => segment.isNotEmpty),
          'api',
          'v1',
          'cafes',
          '$cafeId',
          'manage',
          'rewards',
          if (rewardId != null) '$rewardId',
        ].join('/'),
      );

  @override
  Future<List<Reward>> getRewards(int cafeId) async {
    final response = await _client.get(_rewardsUri(cafeId), headers: _headers);
    final body = _decode(response);
    return (body['rewards'] as List<dynamic>)
        .map((item) => Reward.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Reward> createReward(
    int cafeId, {
    required String name,
    String? description,
    required int pointsCost,
  }) async {
    final response = await _client.post(
      _rewardsUri(cafeId),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'description': description,
        'pointsCost': pointsCost,
      }),
    );
    return Reward.fromJson(_decode(response)['reward'] as Map<String, dynamic>);
  }

  @override
  Future<Reward> updateReward(
    int cafeId,
    int rewardId,
    Map<String, Object?> changes,
  ) async {
    final response = await _client.patch(
      _rewardsUri(cafeId, rewardId),
      headers: _headers,
      body: jsonEncode(changes),
    );
    return Reward.fromJson(_decode(response)['reward'] as Map<String, dynamic>);
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException {
      throw const RewardApiException('The server returned an unreadable response.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = body['error'] as Map<String, dynamic>?;
      final rawFields = error?['fields'] as Map<String, dynamic>?;
      throw RewardApiException(
        error?['message'] as String? ?? 'The request failed (${response.statusCode}).',
        code: error?['code'] as String?,
        fields: rawFields?.map((key, value) => MapEntry(key, value.toString())) ?? const {},
      );
    }
    return body;
  }
}
