import '../core/utils/week_calculator.dart';

enum TransactionType {
  income,
  expense,
  transfer;

  String get labelEs => switch (this) {
    TransactionType.income => 'Ingreso',
    TransactionType.expense => 'Gasto',
    TransactionType.transfer => 'Transferencia',
  };

  static TransactionType fromJson(String value) =>
      TransactionType.values.byName(value);
}

enum TransactionStatus {
  projected,
  actual;

  String get labelEs => switch (this) {
    TransactionStatus.projected => 'Proyectado',
    TransactionStatus.actual => 'Realizado',
  };

  static TransactionStatus fromJson(String value) =>
      TransactionStatus.values.byName(value);
}

class TransactionModel {
  TransactionModel({
    required this.id,
    required this.type,
    required DateTime date,
    required this.amountCents,
    required this.description,
    required this.status,
    required this.accountId,
    this.destinationAccountId,
    this.conceptId,
    this.recurringRuleId,
    DateTime? originalOccurrenceDate,
  }) : assert(amountCents > 0, 'amountCents debe ser mayor que 0'),
       assert(
         type == TransactionType.transfer
             ? (conceptId == null &&
                   destinationAccountId != null &&
                   destinationAccountId != accountId)
             : (conceptId != null && destinationAccountId == null),
         'Reglas de concepto y cuenta destino inconsistentes con el tipo',
       ),
       date = WeekCalculator.dateOnly(date),
       originalOccurrenceDate = originalOccurrenceDate == null
           ? null
           : WeekCalculator.dateOnly(originalOccurrenceDate);

  final String id;
  final TransactionType type;

  /// Fecha de negocio (siempre sin hora).
  final DateTime date;

  /// Monto en centavos, siempre positivo. El signo lo define [type].
  final int amountCents;
  final String description;
  final TransactionStatus status;

  /// Cuenta principal (en transferencias, la cuenta origen).
  final String accountId;

  /// Cuenta destino (solo para `transfer`).
  final String? destinationAccountId;

  /// Concepto asociado (solo para `income` / `expense`).
  final String? conceptId;

  /// Si proviene de una regla recurrente generada al vuelo, su ID.
  final String? recurringRuleId;

  /// Fecha original de la ocurrencia recurrente (clave de excepción).
  final DateTime? originalOccurrenceDate;

  bool get isRecurringInstance => recurringRuleId != null;

  bool get isProjected => status == TransactionStatus.projected;

  bool get isActual => status == TransactionStatus.actual;

  TransactionModel copyWith({
    String? id,
    TransactionType? type,
    DateTime? date,
    int? amountCents,
    String? description,
    TransactionStatus? status,
    String? accountId,
    String? destinationAccountId,
    bool clearDestinationAccountId = false,
    String? conceptId,
    bool clearConceptId = false,
    String? recurringRuleId,
    bool clearRecurringRuleId = false,
    DateTime? originalOccurrenceDate,
    bool clearOriginalOccurrenceDate = false,
  }) {
    return TransactionModel(
      id: id ?? this.id,
      type: type ?? this.type,
      date: date ?? this.date,
      amountCents: amountCents ?? this.amountCents,
      description: description ?? this.description,
      status: status ?? this.status,
      accountId: accountId ?? this.accountId,
      destinationAccountId: clearDestinationAccountId
          ? null
          : (destinationAccountId ?? this.destinationAccountId),
      conceptId: clearConceptId ? null : (conceptId ?? this.conceptId),
      recurringRuleId: clearRecurringRuleId
          ? null
          : (recurringRuleId ?? this.recurringRuleId),
      originalOccurrenceDate: clearOriginalOccurrenceDate
          ? null
          : (originalOccurrenceDate ?? this.originalOccurrenceDate),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'type': type.name,
    'date': WeekCalculator.toIsoDate(date),
    'amountCents': amountCents,
    'description': description,
    'status': status.name,
    'accountId': accountId,
    'destinationAccountId': destinationAccountId,
    'conceptId': conceptId,
    'recurringRuleId': recurringRuleId,
    'originalOccurrenceDate': originalOccurrenceDate == null
        ? null
        : WeekCalculator.toIsoDate(originalOccurrenceDate!),
  };

  factory TransactionModel.fromJson(Map<String, dynamic> json) {
    final rawOriginalDate = json['originalOccurrenceDate'] as String?;
    final type = TransactionType.fromJson(json['type'] as String);
    final amountCents = json['amountCents'] as int;
    final accountId = json['accountId'] as String;
    final destinationAccountId = json['destinationAccountId'] as String?;
    final conceptId = (json['conceptId'] ?? json['subcategoryId']) as String?;

    if (amountCents <= 0) {
      throw const FormatException('amountCents debe ser mayor que 0');
    }
    if (type == TransactionType.transfer) {
      if (conceptId != null ||
          destinationAccountId == null ||
          destinationAccountId == accountId) {
        throw const FormatException(
          'Transferencia inválida (cuenta destino o concepto)',
        );
      }
    } else if (conceptId == null || destinationAccountId != null) {
      throw const FormatException(
        'Movimiento de ingreso/gasto inválido (concepto o cuenta destino)',
      );
    }

    return TransactionModel(
      id: json['id'] as String,
      type: type,
      date: WeekCalculator.parseIsoDate(json['date'] as String),
      amountCents: amountCents,
      description: json['description'] as String,
      status: TransactionStatus.fromJson(json['status'] as String),
      accountId: accountId,
      destinationAccountId: destinationAccountId,
      conceptId: conceptId,
      recurringRuleId: json['recurringRuleId'] as String?,
      originalOccurrenceDate: rawOriginalDate == null
          ? null
          : WeekCalculator.parseIsoDate(rawOriginalDate),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TransactionModel &&
        other.id == id &&
        other.type == type &&
        WeekCalculator.isSameDay(other.date, date) &&
        other.amountCents == amountCents &&
        other.description == description &&
        other.status == status &&
        other.accountId == accountId &&
        other.destinationAccountId == destinationAccountId &&
        other.conceptId == conceptId &&
        other.recurringRuleId == recurringRuleId &&
        (other.originalOccurrenceDate == null &&
                originalOccurrenceDate == null ||
            (other.originalOccurrenceDate != null &&
                originalOccurrenceDate != null &&
                WeekCalculator.isSameDay(
                  other.originalOccurrenceDate!,
                  originalOccurrenceDate!,
                )));
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    date.year,
    date.month,
    date.day,
    amountCents,
    description,
    status,
    accountId,
    destinationAccountId,
    conceptId,
    recurringRuleId,
    originalOccurrenceDate,
  );
}
