import '../../core/api_client.dart';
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

class HttpPurchaseRepository implements PurchaseRepository {
  HttpPurchaseRepository({required this.api});

  final ApiClient api;

  @override
  Future<MemberLookupResult> lookupMember(int cafeId, String query) async {
    try {
      final code = query.trim();
      final key = code.startsWith('PHERK_MEMBER:') ? 'qrPayload' : 'memberId';
      final response = await api.post('/api/v1/cafes/$cafeId/members/lookup', {
        key: code,
      });
      return MemberLookupResult.fromJson(
        response['member'] as Map<String, dynamic>,
      );
    } on ApiError catch (error) {
      throw PurchaseApiException(
        error.message,
        code: error.code,
        status: error.status,
        fields: error.fields,
      );
    }
  }

  @override
  Future<PurchaseRecord> recordPurchase(
    int cafeId, {
    required String memberId,
    required int amountCents,
    required String receiptReference,
  }) async {
    try {
      final response = await api.post('/api/v1/cafes/$cafeId/purchases', {
        'memberId': memberId.trim(),
        'amountCents': amountCents,
        'receiptReference': receiptReference.trim(),
      });
      return PurchaseRecord.fromJson(
        response['purchase'] as Map<String, dynamic>,
        replayed: response['replayed'] == true,
      );
    } on ApiError catch (error) {
      throw PurchaseApiException(
        error.message,
        code: error.code,
        status: error.status,
        fields: error.fields,
      );
    }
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
  )?
  onRecord;

  @override
  Future<MemberLookupResult> lookupMember(int cafeId, String query) async {
    if (onLookup != null) return onLookup!(cafeId, query);
    final trimmed = query.trim();
    if (trimmed.toUpperCase().startsWith('PHERK_REWARD:')) {
      throw const PurchaseApiException(
        'Scan a membership QR, not a reward QR.',
        code: 'WRONG_QR_TYPE',
        status: 400,
      );
    }
    final normalized = trimmed
        .replaceFirst('PHERK_MEMBER:', '')
        .trim()
        .toUpperCase();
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
