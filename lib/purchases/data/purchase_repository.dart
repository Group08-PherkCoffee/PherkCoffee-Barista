import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/purchase.dart';

abstract interface class PurchaseRepository {
  Future<MemberLookupResult> lookupMember(int cafeId, String query);

  Future<PurchaseRecord> recordPurchase(
    int cafeId, {
    required String memberId,
    required int amountCents,
    required String receiptReference,
  });
}

class PurchaseApiException implements Exception {
  const PurchaseApiException(
    this.message, {
    this.code,
    this.fields = const {},
  });

  final String message;
  final String? code;
  final Map<String, String> fields;

  @override
  String toString() => message;
}

class HttpPurchaseRepository implements PurchaseRepository {
  HttpPurchaseRepository({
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

  Uri _uri(List<String> segments) => baseUri.replace(
        path: [
          ...baseUri.pathSegments.where((s) => s.isNotEmpty),
          'api',
          'v1',
          ...segments,
        ].join('/'),
      );

  @override
  Future<MemberLookupResult> lookupMember(int cafeId, String query) async {
    final response = await _client.post(
      _uri(['cafes', '$cafeId', 'members', 'lookup']),
      headers: _headers,
      body: jsonEncode({'memberId': query.trim()}),
    );
    final body = _decode(response);
    final memberData = body['member'] as Map<String, dynamic>;
    return MemberLookupResult.fromJson(memberData);
  }

  @override
  Future<PurchaseRecord> recordPurchase(
    int cafeId, {
    required String memberId,
    required int amountCents,
    required String receiptReference,
  }) async {
    final response = await _client.post(
      _uri(['cafes', '$cafeId', 'purchases']),
      headers: _headers,
      body: jsonEncode({
        'memberId': memberId.trim(),
        'amountCents': amountCents,
        'receiptReference': receiptReference.trim(),
      }),
    );
    final body = _decode(response);
    final purchaseData = body['purchase'] as Map<String, dynamic>;
    final isReplayed = body['replayed'] == true;
    return PurchaseRecord.fromJson(purchaseData, replayed: isReplayed);
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> body = const {};
    try {
      if (response.body.isNotEmpty) {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }

    final error = body['error'] as Map<String, dynamic>? ?? const {};
    final fields = (error['fields'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, v.toString()),
        ) ??
        const <String, String>{};

    throw PurchaseApiException(
      error['message'] as String? ?? 'Request failed (${response.statusCode}).',
      code: error['code'] as String?,
      fields: fields,
    );
  }
}

class FakePurchaseRepository implements PurchaseRepository {
  FakePurchaseRepository({
    this.members = const {},
    this.initialPurchases = const [],
    this.onLookup,
    this.onRecord,
  }) : purchases = [...initialPurchases];

  final Map<String, MemberLookupResult> members;
  final List<PurchaseRecord> initialPurchases;
  final List<PurchaseRecord> purchases;

  Future<MemberLookupResult> Function(int cafeId, String query)? onLookup;
  Future<PurchaseRecord> Function(
    int cafeId,
    String memberId,
    int amountCents,
    String receiptReference,
  )? onRecord;

  @override
  Future<MemberLookupResult> lookupMember(int cafeId, String query) async {
    if (onLookup != null) return onLookup!(cafeId, query);
    final normalized = query.replaceFirst('PHERK_MEMBER:', '').trim().toUpperCase();
    final member = members[normalized];
    if (member == null) {
      throw const PurchaseApiException(
        'Member not found for this cafe.',
        code: 'MEMBER_NOT_FOUND',
      );
    }
    return member;
  }

  @override
  Future<PurchaseRecord> recordPurchase(
    int cafeId, {
    required String memberId,
    required int amountCents,
    required String receiptReference,
  }) async {
    if (onRecord != null) {
      return onRecord!(cafeId, memberId, amountCents, receiptReference);
    }

    final normalizedReceipt = receiptReference.trim().toUpperCase();
    final existing = purchases.where(
      (p) => p.receiptReference.trim().toUpperCase() == normalizedReceipt,
    );

    if (existing.isNotEmpty) {
      final prev = existing.first;
      if (prev.amountCents != amountCents) {
        throw const PurchaseApiException(
          'That receipt was already used for a different purchase.',
          code: 'RECEIPT_CONFLICT',
        );
      }
      return PurchaseRecord(
        id: prev.id,
        receiptReference: prev.receiptReference,
        amountCents: prev.amountCents,
        awardedPoints: prev.awardedPoints,
        pointsBalance: prev.pointsBalance,
        createdAt: prev.createdAt,
        replayed: true,
      );
    }

    // Default rate: 1 pt per dollar, floor rounding
    final awarded = amountCents ~/ 100;
    final member = members[memberId.trim().toUpperCase()];
    final prevBalance = member?.pointsBalance ?? 0;
    final newBalance = prevBalance + awarded;

    final record = PurchaseRecord(
      id: purchases.length + 1,
      receiptReference: receiptReference.trim(),
      amountCents: amountCents,
      awardedPoints: awarded,
      pointsBalance: newBalance,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      replayed: false,
    );
    purchases.add(record);
    return record;
  }
}
