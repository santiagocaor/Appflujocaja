/// Nivel 3 de la jerarquía (bajo Categoría):
/// Macro-categoría -> Categoría -> Subcategoría -> Concepto.
class SubcategoryModel {
  const SubcategoryModel({
    required this.id,
    required this.categoryId,
    required this.name,
    this.iconCodePoint,
    this.sortOrder = 0,
    this.isArchived = false,
  });

  final String id;
  final String categoryId;
  final String name;

  /// Código de ícono opcional de Material Icons. Si es null, hereda de la Categoría/Macro-categoría.
  final int? iconCodePoint;
  final int sortOrder;
  final bool isArchived;

  SubcategoryModel copyWith({
    String? id,
    String? categoryId,
    String? name,
    int? iconCodePoint,
    bool clearIconCodePoint = false,
    int? sortOrder,
    bool? isArchived,
  }) {
    return SubcategoryModel(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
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
    'categoryId': categoryId,
    'name': name,
    'iconCodePoint': iconCodePoint,
    'sortOrder': sortOrder,
    'isArchived': isArchived,
  };

  factory SubcategoryModel.fromJson(Map<String, dynamic> json) {
    return SubcategoryModel(
      id: json['id'] as String,
      categoryId: (json['categoryId'] ?? json['macroCategoryId']) as String,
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
        other.categoryId == categoryId &&
        other.name == name &&
        other.iconCodePoint == iconCodePoint &&
        other.sortOrder == sortOrder &&
        other.isArchived == isArchived;
  }

  @override
  int get hashCode => Object.hash(
    id,
    categoryId,
    name,
    iconCodePoint,
    sortOrder,
    isArchived,
  );
}
