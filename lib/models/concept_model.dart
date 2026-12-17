import '../core/utils/week_calculator.dart';

enum BudgetPeriod {
  weekly,
  monthly;

  String get labelEs => switch (this) {
    BudgetPeriod.weekly => 'Semanal',
    BudgetPeriod.monthly => 'Mensual',
  };

  static BudgetPeriod fromJson(String value) =>
      BudgetPeriod.values.byName(value);
}

/// Nivel 3 (hoja) de la jerarquía:
/// Macro-categoría -> Subcategoría -> Concepto.
///
/// Los movimientos (ingresos/gastos) y presupuestos opcionales se asocian a un Concepto.
class ConceptModel {
  const ConceptModel({
    required this.id,
    required this.subcategoryId,
    required this.name,
    this.budgetCents,
    this.budgetPeriod,
    this.sortOrder = 0,
    this.isArchived = false,
  });

  final String id;
  final String subcategoryId;
  final String name;

  /// Presupuesto opcional en centavos (positivo).
  final int? budgetCents;

  /// Periodicidad del presupuesto: semanal o mensual (mes de la matriz).
  final BudgetPeriod? budgetPeriod;
  final int sortOrder;
  final bool isArchived;

  /// Presupuesto semanal aplicable a [week], o `null` si el concepto no tiene
  /// presupuesto semanal.
  ///
  /// Las semanas recortadas al límite del mes (ej. `28-31 Dic`, 4 días)
  /// reciben la parte proporcional a sus días: `presupuesto × días / 7`,
  /// redondeado al centavo más cercano. Una semana completa recibe el
  /// presupuesto entero.
  int? weeklyBudgetCentsFor(WeekRange week) {
    final budget = budgetCents;
    if (budget == null || budgetPeriod != BudgetPeriod.weekly) return null;
    final days = week.dayCount;
    if (days >= 7) return budget;
    return (budget * days * 2 + 7) ~/ 14;
  }

  ConceptModel copyWith({
    String? id,
    String? subcategoryId,
    String? name,
    int? budgetCents,
    bool clearBudget = false,
    BudgetPeriod? budgetPeriod,
    int? sortOrder,
    bool? isArchived,
  }) {
    return ConceptModel(
      id: id ?? this.id,
      subcategoryId: subcategoryId ?? this.subcategoryId,
      name: name ?? this.name,
      budgetCents: clearBudget ? null : (budgetCents ?? this.budgetCents),
      budgetPeriod: clearBudget ? null : (budgetPeriod ?? this.budgetPeriod),
      sortOrder: sortOrder ?? this.sortOrder,
      isArchived: isArchived ?? this.isArchived,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'subcategoryId': subcategoryId,
    'name': name,
    'budgetCents': budgetCents,
    'budgetPeriod': budgetPeriod?.name,
    'sortOrder': sortOrder,
    'isArchived': isArchived,
  };

  factory ConceptModel.fromJson(Map<String, dynamic> json) {
    final rawPeriod = json['budgetPeriod'] as String?;
    return ConceptModel(
      id: json['id'] as String,
      subcategoryId:
          (json['subcategoryId'] ?? json['categoryId']) as String,
      name: json['name'] as String,
      budgetCents: json['budgetCents'] as int?,
      budgetPeriod: rawPeriod == null ? null : BudgetPeriod.fromJson(rawPeriod),
      sortOrder: (json['sortOrder'] as int?) ?? 0,
      isArchived: (json['isArchived'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ConceptModel &&
        other.id == id &&
        other.subcategoryId == subcategoryId &&
        other.name == name &&
        other.budgetCents == budgetCents &&
        other.budgetPeriod == budgetPeriod &&
        other.sortOrder == sortOrder &&
        other.isArchived == isArchived;
  }

  @override
  int get hashCode => Object.hash(
    id,
    subcategoryId,
    name,
    budgetCents,
    budgetPeriod,
    sortOrder,
    isArchived,
  );
}
