class MemberLookupResult {
  const MemberLookupResult({
    required this.memberId,
    required this.name,
    required this.pointsBalance,
  });

  final String memberId;
  final String name;
  final int pointsBalance;

  factory MemberLookupResult.fromJson(Map<String, dynamic> json) =>
      MemberLookupResult(
        memberId: json['memberId'] as String,
        name: json['name'] as String,
        pointsBalance: json['pointsBalance'] as int,
      );

  Map<String, dynamic> toJson() => {
        'memberId': memberId,
        'name': name,
        'pointsBalance': pointsBalance,
      };
}

class PurchaseRecord {
  const PurchaseRecord({
    required this.id,
    required this.receiptReference,
    required this.amountCents,
    required this.awardedPoints,
    required this.pointsBalance,
    required this.createdAt,
    this.replayed = false,
  });

  final int id;
  final String receiptReference;
  final int amountCents;
  final int awardedPoints;
  final int pointsBalance;
  final String createdAt;
  final bool replayed;

  double get amountDollars => amountCents / 100.0;

  factory PurchaseRecord.fromJson(
    Map<String, dynamic> json, {
    bool replayed = false,
  }) =>
      PurchaseRecord(
        id: json['id'] as int,
        receiptReference: json['receiptReference'] as String,
        amountCents: json['amountCents'] as int,
        awardedPoints: json['awardedPoints'] as int,
        pointsBalance: json['pointsBalance'] as int,
        createdAt: json['createdAt'] as String,
        replayed: replayed,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'receiptReference': receiptReference,
        'amountCents': amountCents,
        'awardedPoints': awardedPoints,
        'pointsBalance': pointsBalance,
        'createdAt': createdAt,
        'replayed': replayed,
      };
}
