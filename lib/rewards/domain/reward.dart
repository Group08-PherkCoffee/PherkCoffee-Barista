class Reward {
  const Reward({
    required this.id,
    required this.cafeId,
    required this.name,
    required this.pointsCost,
    required this.isActive,
    this.description,
  });

  final int id;
  final int cafeId;
  final String name;
  final String? description;
  final int pointsCost;
  final bool isActive;

  factory Reward.fromJson(Map<String, dynamic> json) => Reward(
        id: json['id'] as int,
        cafeId: json['cafeId'] as int,
        name: json['name'] as String,
        description: json['description'] as String?,
        pointsCost: json['pointsCost'] as int,
        isActive: json['isActive'] as bool,
      );
}
