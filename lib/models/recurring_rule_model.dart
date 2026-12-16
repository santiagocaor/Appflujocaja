import '../core/utils/week_calculator.dart';
import 'transaction_model.dart';

enum RecurrenceFrequency {
  once,
  weekly,
  biweekly,
  semiMonthly,
  monthly,
  everyXDays;

  String get labelEs => switch (this) {
    RecurrenceFrequency.once => 'Única',
    RecurrenceFrequency.weekly => 'Semanal',
    RecurrenceFrequency.biweekly => 'Cada 14 días (biweekly)',
    RecurrenceFrequency.semiMonthly => 'Quincenal fijo (2 veces al mes)',
    RecurrenceFrequency.monthly => 'Mensual',
    RecurrenceFrequency.everyXDays => 'Cada X días',
  };

  static RecurrenceFrequency fromJson(String value) =>
      RecurrenceFrequency.values.byName(value);
}

class RecurringRuleModel {
  RecurringRuleModel({
    required this.id,
    required this.type,
    required DateTime startDate,
    DateTime? endDate,
    this.maxOccurrences,
    required this.frequency,
    this.intervalDays,
    int? dayOfMonth,
    int? secondDayOfMonth,
    required this.amountCents,
    required this.description,
    required this.accountId,
    this.destinationAccountId,
    this.conceptId,
    this.defaultStatus = TransactionStatus.projected,
  }) : assert(amountCents > 0, 'amountCents debe ser mayor que 0'),
       assert(
         frequency != RecurrenceFrequency.everyXDays ||
             (intervalDays != null && intervalDays > 0),
         'intervalDays es obligatorio y > 0 para everyXDays',
       ),
       assert(
         maxOccurrences == null || maxOccurrences > 0,
         'maxOccurrences debe ser > 0 si se especifica',
       ),
       assert(
         type == TransactionType.transfer
             ? (conceptId == null &&
                   destinationAccountId != null &&
                   destinationAccountId != accountId)
             : (conceptId != null && destinationAccountId == null),
         'Reglas de concepto y cuenta destino inconsistentes con el tipo',
       ),
       startDate = WeekCalculator.dateOnly(startDate),
       endDate = endDate == null ? null : WeekCalculator.dateOnly(endDate),
       dayOfMonth =
           dayOfMonth ??
           (frequency == RecurrenceFrequency.monthly ||
                   frequency == RecurrenceFrequency.semiMonthly
               ? startDate.day
               : null),
       secondDayOfMonth =
           secondDayOfMonth ??
           (frequency == RecurrenceFrequency.semiMonthly
               ? ((dayOfMonth ?? startDate.day) <= 15
                     ? (dayOfMonth ?? startDate.day) + 15
                     : 15)
               : null);

  final String id;
  final TransactionType type;
  final DateTime startDate;
  final DateTime? endDate;
  final int? maxOccurrences;
  final RecurrenceFrequency frequency;

  /// Intervalo en días para [RecurrenceFrequency.everyXDays].
  final int? intervalDays;

  /// Día fijo del mes (1..31) para [RecurrenceFrequency.monthly] o primer día
  /// de pago para [RecurrenceFrequency.semiMonthly].
  /// Si un mes tiene menos días (ej. 31 en febrero), se usa el último día.
  final int? dayOfMonth;

  /// Segundo día fijo del mes (1..31) para [RecurrenceFrequency.semiMonthly]
  /// (ej. 1 y 15, o 15 y 30). Si un mes tiene menos días, usa el último día.
  final int? secondDayOfMonth;

  final int amountCents;
  final String description;
  final String accountId;
  final String? destinationAccountId;
  final String? conceptId;
  final TransactionStatus defaultStatus;

  RecurringRuleModel copyWith({
    String? id,
    TransactionType? type,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    int? maxOccurrences,
    bool clearMaxOccurrences = false,
    RecurrenceFrequency? frequency,
    int? intervalDays,
    int? dayOfMonth,
    int? secondDayOfMonth,
    int? amountCents,
    String? description,
    String? accountId,
    String? destinationAccountId,
    bool clearDestinationAccountId = false,
    String? conceptId,
    bool clearConceptId = false,
    TransactionStatus? defaultStatus,
  }) {
    return RecurringRuleModel(
      id: id ?? this.id,
      type: type ?? this.type,
      startDate: startDate ?? this.startDate,
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      maxOccurrences: clearMaxOccurrences
          ? null
          : (maxOccurrences ?? this.maxOccurrences),
      frequency: frequency ?? this.frequency,
      intervalDays: intervalDays ?? this.intervalDays,
      dayOfMonth: dayOfMonth ?? this.dayOfMonth,
      secondDayOfMonth: secondDayOfMonth ?? this.secondDayOfMonth,
      amountCents: amountCents ?? this.amountCents,
      description: description ?? this.description,
      accountId: accountId ?? this.accountId,
      destinationAccountId: clearDestinationAccountId
          ? null
          : (destinationAccountId ?? this.destinationAccountId),
      conceptId: clearConceptId ? null : (conceptId ?? this.conceptId),
      defaultStatus: defaultStatus ?? this.defaultStatus,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'type': type.name,
    'startDate': WeekCalculator.toIsoDate(startDate),
    'endDate': endDate == null ? null : WeekCalculator.toIsoDate(endDate!),
    'maxOccurrences': maxOccurrences,
    'frequency': frequency.name,
    'intervalDays': intervalDays,
    'dayOfMonth': dayOfMonth,
    'secondDayOfMonth': secondDayOfMonth,
    'amountCents': amountCents,
    'description': description,
    'accountId': accountId,
    'destinationAccountId': destinationAccountId,
    'conceptId': conceptId,
    'defaultStatus': defaultStatus.name,
  };

  factory RecurringRuleModel.fromJson(Map<String, dynamic> json) {
    final rawEndDate = json['endDate'] as String?;
    return RecurringRuleModel(
      id: json['id'] as String,
      type: TransactionType.fromJson(json['type'] as String),
      startDate: WeekCalculator.parseIsoDate(json['startDate'] as String),
      endDate: rawEndDate == null
          ? null
          : WeekCalculator.parseIsoDate(rawEndDate),
      maxOccurrences: json['maxOccurrences'] as int?,
      frequency: RecurrenceFrequency.fromJson(json['frequency'] as String),
      intervalDays: json['intervalDays'] as int?,
      dayOfMonth: json['dayOfMonth'] as int?,
      secondDayOfMonth: json['secondDayOfMonth'] as int?,
      amountCents: json['amountCents'] as int,
      description: json['description'] as String,
      accountId: json['accountId'] as String,
      destinationAccountId: json['destinationAccountId'] as String?,
      conceptId: (json['conceptId'] ?? json['subcategoryId']) as String?,
      defaultStatus: json['defaultStatus'] == null
          ? TransactionStatus.projected
          : TransactionStatus.fromJson(json['defaultStatus'] as String),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RecurringRuleModel &&
        other.id == id &&
        other.type == type &&
        WeekCalculator.isSameDay(other.startDate, startDate) &&
        ((other.endDate == null && endDate == null) ||
            (other.endDate != null &&
                endDate != null &&
                WeekCalculator.isSameDay(other.endDate!, endDate!))) &&
        other.maxOccurrences == maxOccurrences &&
        other.frequency == frequency &&
        other.intervalDays == intervalDays &&
        other.dayOfMonth == dayOfMonth &&
        other.secondDayOfMonth == secondDayOfMonth &&
        other.amountCents == amountCents &&
        other.description == description &&
        other.accountId == accountId &&
        other.destinationAccountId == destinationAccountId &&
        other.conceptId == conceptId &&
        other.defaultStatus == defaultStatus;
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    startDate,
    endDate,
    maxOccurrences,
    frequency,
    intervalDays,
    dayOfMonth,
    secondDayOfMonth,
    amountCents,
    description,
    accountId,
    destinationAccountId,
    conceptId,
    defaultStatus,
  );
}
