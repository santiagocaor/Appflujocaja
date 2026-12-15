import '../core/utils/week_calculator.dart';
import 'transaction_model.dart';

enum RecurrenceExceptionType {
  modified,
  deleted;

  static RecurrenceExceptionType fromJson(String value) =>
      RecurrenceExceptionType.values.byName(value);
}

class RecurrenceExceptionModel {
  RecurrenceExceptionModel({
    required this.id,
    required this.ruleId,
    required DateTime originalDate,
    required this.exceptionType,
    DateTime? overrideDate,
    this.overrideAmountCents,
    this.overrideDescription,
    this.overrideAccountId,
    this.overrideDestinationAccountId,
    this.overrideConceptId,
    this.overrideStatus,
  }) : assert(
         overrideAmountCents == null || overrideAmountCents > 0,
         'overrideAmountCents debe ser > 0 si se especifica',
       ),
       originalDate = WeekCalculator.dateOnly(originalDate),
       overrideDate = overrideDate == null
           ? null
           : WeekCalculator.dateOnly(overrideDate);

  final String id;
  final String ruleId;

  /// Fecha original en la que caía la ocurrencia dentro de la regla.
  final DateTime originalDate;
  final RecurrenceExceptionType exceptionType;

  final DateTime? overrideDate;
  final int? overrideAmountCents;
  final String? overrideDescription;
  final String? overrideAccountId;
  final String? overrideDestinationAccountId;
  final String? overrideConceptId;
  final TransactionStatus? overrideStatus;

  RecurrenceExceptionModel copyWith({
    String? id,
    String? ruleId,
    DateTime? originalDate,
    RecurrenceExceptionType? exceptionType,
    DateTime? overrideDate,
    int? overrideAmountCents,
    String? overrideDescription,
    String? overrideAccountId,
    String? overrideDestinationAccountId,
    String? overrideConceptId,
    TransactionStatus? overrideStatus,
  }) {
    return RecurrenceExceptionModel(
      id: id ?? this.id,
      ruleId: ruleId ?? this.ruleId,
      originalDate: originalDate ?? this.originalDate,
      exceptionType: exceptionType ?? this.exceptionType,
      overrideDate: overrideDate ?? this.overrideDate,
      overrideAmountCents: overrideAmountCents ?? this.overrideAmountCents,
      overrideDescription: overrideDescription ?? this.overrideDescription,
      overrideAccountId: overrideAccountId ?? this.overrideAccountId,
      overrideDestinationAccountId:
          overrideDestinationAccountId ?? this.overrideDestinationAccountId,
      overrideConceptId: overrideConceptId ?? this.overrideConceptId,
      overrideStatus: overrideStatus ?? this.overrideStatus,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'ruleId': ruleId,
    'originalDate': WeekCalculator.toIsoDate(originalDate),
    'exceptionType': exceptionType.name,
    'overrideDate': overrideDate == null
        ? null
        : WeekCalculator.toIsoDate(overrideDate!),
    'overrideAmountCents': overrideAmountCents,
    'overrideDescription': overrideDescription,
    'overrideAccountId': overrideAccountId,
    'overrideDestinationAccountId': overrideDestinationAccountId,
    'overrideConceptId': overrideConceptId,
    'overrideStatus': overrideStatus?.name,
  };

  factory RecurrenceExceptionModel.fromJson(Map<String, dynamic> json) {
    final rawOverrideDate = json['overrideDate'] as String?;
    final rawStatus = json['overrideStatus'] as String?;
    return RecurrenceExceptionModel(
      id: json['id'] as String,
      ruleId: json['ruleId'] as String,
      originalDate: WeekCalculator.parseIsoDate(json['originalDate'] as String),
      exceptionType: RecurrenceExceptionType.fromJson(
        json['exceptionType'] as String,
      ),
      overrideDate: rawOverrideDate == null
          ? null
          : WeekCalculator.parseIsoDate(rawOverrideDate),
      overrideAmountCents: json['overrideAmountCents'] as int?,
      overrideDescription: json['overrideDescription'] as String?,
      overrideAccountId: json['overrideAccountId'] as String?,
      overrideDestinationAccountId:
          json['overrideDestinationAccountId'] as String?,
      overrideConceptId:
          (json['overrideConceptId'] ?? json['overrideSubcategoryId'])
              as String?,
      overrideStatus: rawStatus == null
          ? null
          : TransactionStatus.fromJson(rawStatus),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RecurrenceExceptionModel &&
        other.id == id &&
        other.ruleId == ruleId &&
        WeekCalculator.isSameDay(other.originalDate, originalDate) &&
        other.exceptionType == exceptionType &&
        ((other.overrideDate == null && overrideDate == null) ||
            (other.overrideDate != null &&
                overrideDate != null &&
                WeekCalculator.isSameDay(other.overrideDate!, overrideDate!))) &&
        other.overrideAmountCents == overrideAmountCents &&
        other.overrideDescription == overrideDescription &&
        other.overrideAccountId == overrideAccountId &&
        other.overrideDestinationAccountId == overrideDestinationAccountId &&
        other.overrideConceptId == overrideConceptId &&
        other.overrideStatus == overrideStatus;
  }

  @override
  int get hashCode => Object.hash(
    id,
    ruleId,
    originalDate,
    exceptionType,
    overrideDate,
    overrideAmountCents,
    overrideDescription,
    overrideAccountId,
    overrideDestinationAccountId,
    overrideConceptId,
    overrideStatus,
  );
}
