enum MacroCategoryType {
  income,
  expense;

  String get labelEs => switch (this) {
    MacroCategoryType.income => 'Ingreso',
    MacroCategoryType.expense => 'Gasto',
  };

  static MacroCategoryType fromJson(String value) =>
      MacroCategoryType.values.byName(value);
}

/// Nivel 1 de la jerarquía (bajo Ingresos o Gastos):
/// Macro-categoría -> Subcategoría -> Concepto.
class MacroCategoryModel {
  const MacroCategoryModel({
    required this.id,
    required this.name,
    required this.type,
    required this.colorValue,
    required this.iconCodePoint,
    this.sortOrder = 0,
    this.isArchived = false,
  });

  final String id;
  final String name;
  final MacroCategoryType type;

  /// Color ARGB de 32 bits (ej. `0xFF2E7D32`).
  final int colorValue;

  /// Código de ícono de Material Icons (ej. `Icons.home_outlined.codePoint`).
  final int iconCodePoint;
  final int sortOrder;
  final bool isArchived;

  MacroCategoryModel copyWith({
    String? id,
    String? name,
    MacroCategoryType? type,
    int? colorValue,
    int? iconCodePoint,
    int? sortOrder,
    bool? isArchived,
  }) {
    return MacroCategoryModel(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      colorValue: colorValue ?? this.colorValue,
      iconCodePoint: iconCodePoint ?? this.iconCodePoint,
      sortOrder: sortOrder ?? this.sortOrder,
      isArchived: isArchived ?? this.isArchived,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'type': type.name,
    'colorValue': colorValue,
    'iconCodePoint': iconCodePoint,
    'sortOrder': sortOrder,
    'isArchived': isArchived,
  };

  factory MacroCategoryModel.fromJson(Map<String, dynamic> json) {
    return MacroCategoryModel(
      id: json['id'] as String,
      name: json['name'] as String,
      type: MacroCategoryType.fromJson(json['type'] as String),
      colorValue: json['colorValue'] as int,
      iconCodePoint: json['iconCodePoint'] as int,
      sortOrder: (json['sortOrder'] as int?) ?? 0,
      isArchived: (json['isArchived'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MacroCategoryModel &&
        other.id == id &&
        other.name == name &&
        other.type == type &&
        other.colorValue == colorValue &&
        other.iconCodePoint == iconCodePoint &&
        other.sortOrder == sortOrder &&
        other.isArchived == isArchived;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    type,
    colorValue,
    iconCodePoint,
    sortOrder,
    isArchived,
  );
}
