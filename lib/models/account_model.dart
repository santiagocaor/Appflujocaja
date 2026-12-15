enum AccountType {
  bank,
  creditCard,
  cash;

  String get labelEs => switch (this) {
    AccountType.bank => 'Banco',
    AccountType.creditCard => 'Tarjeta de Crédito',
    AccountType.cash => 'Efectivo',
  };

  static AccountType fromJson(String value) =>
      AccountType.values.byName(value);
}

class AccountModel {
  const AccountModel({
    required this.id,
    required this.name,
    required this.type,
    required this.initialBalanceCents,
    this.isArchived = false,
  });

  final String id;
  final String name;
  final AccountType type;

  /// Saldo inicial en centavos al comienzo de la semana de fecha de inicio.
  /// Puede ser negativo (ej. deuda inicial de Tarjeta de Crédito).
  final int initialBalanceCents;
  final bool isArchived;

  AccountModel copyWith({
    String? id,
    String? name,
    AccountType? type,
    int? initialBalanceCents,
    bool? isArchived,
  }) {
    return AccountModel(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      initialBalanceCents: initialBalanceCents ?? this.initialBalanceCents,
      isArchived: isArchived ?? this.isArchived,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'type': type.name,
    'initialBalanceCents': initialBalanceCents,
    'isArchived': isArchived,
  };

  factory AccountModel.fromJson(Map<String, dynamic> json) {
    return AccountModel(
      id: json['id'] as String,
      name: json['name'] as String,
      type: AccountType.fromJson(json['type'] as String),
      initialBalanceCents: json['initialBalanceCents'] as int,
      isArchived: (json['isArchived'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AccountModel &&
        other.id == id &&
        other.name == name &&
        other.type == type &&
        other.initialBalanceCents == initialBalanceCents &&
        other.isArchived == isArchived;
  }

  @override
  int get hashCode =>
      Object.hash(id, name, type, initialBalanceCents, isArchived);
}
