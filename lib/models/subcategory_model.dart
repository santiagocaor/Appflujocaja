/// Nivel 2 de la jerarquía:
/// Macro-categoría -> Subcategoría -> Concepto.
class SubcategoryModel {
  const SubcategoryModel({
    required this.id,
    required this.macroCategoryId,
    required this.name,
    this.iconCodePoint,
    this.sortOrder = 0,
    this.isArchived = false,
  });

  final String id;
  final String macroCategoryId;
  final String name;

  /// Código de ícono opcional de Material Icons. Si es null, hereda de la Macro-categoría.
  final int? iconCodePoint;
  final int sortOrder;
  final bool isArchived;

  SubcategoryModel copyWith({
    String? id,
    String? macroCategoryId,
    String? name,
    int? iconCodePoint,
    bool clearIconCodePoint = false,
    int? sortOrder,
    bool? isArchived,
  }) {
    return SubcategoryModel(
      id: id ?? this.id,
      macroCategoryId: macroCategoryId ?? this.macroCategoryId,
      name: name ?? this.name,
      iconCodePoint: clearIconCodePoint
          ? null
          : (iconCodePoint ?? this.iconCodePoint),
      sortOrder: sortOrder ?? this.sortOrder,
      isArchived: isArchived ?? this.isArchived,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'macroCategoryId': macroCategoryId,
    'name': name,
    'iconCodePoint': iconCodePoint,
    'sortOrder': sortOrder,
    'isArchived': isArchived,
  };

  factory SubcategoryModel.fromJson(Map<String, dynamic> json) {
    return SubcategoryModel(
      id: json['id'] as String,
      macroCategoryId:
          (json['macroCategoryId'] ?? json['categoryId']) as String,
      name: json['name'] as String,
      iconCodePoint: json['iconCodePoint'] as int?,
      sortOrder: (json['sortOrder'] as int?) ?? 0,
      isArchived: (json['isArchived'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SubcategoryModel &&
        other.id == id &&
        other.macroCategoryId == macroCategoryId &&
        other.name == name &&
        other.iconCodePoint == iconCodePoint &&
        other.sortOrder == sortOrder &&
        other.isArchived == isArchived;
  }

  @override
  int get hashCode => Object.hash(
    id,
    macroCategoryId,
    name,
    iconCodePoint,
    sortOrder,
    isArchived,
  );
}
