import '../core/utils/week_calculator.dart';

class AppSettingsModel {
  AppSettingsModel({
    required DateTime startDate,
    this.lowBalanceThresholdCents = 0,
  }) : startDate = WeekCalculator.startOfWeek(startDate);

  /// Fecha de inicio de la proyección, siempre normalizada al lunes de su semana.
  /// Los saldos iniciales de las cuentas representan el saldo al comienzo de esta semana.
  final DateTime startDate;

  /// Umbral mínimo en centavos para resaltar en rojo el Saldo Final (por defecto 0).
  final int lowBalanceThresholdCents;

  AppSettingsModel copyWith({
    DateTime? startDate,
    int? lowBalanceThresholdCents,
  }) {
    return AppSettingsModel(
      startDate: startDate ?? this.startDate,
      lowBalanceThresholdCents:
          lowBalanceThresholdCents ?? this.lowBalanceThresholdCents,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'startDate': WeekCalculator.toIsoDate(startDate),
    'lowBalanceThresholdCents': lowBalanceThresholdCents,
  };

  factory AppSettingsModel.fromJson(Map<String, dynamic> json) {
    return AppSettingsModel(
      startDate: WeekCalculator.parseIsoDate(json['startDate'] as String),
      lowBalanceThresholdCents:
          (json['lowBalanceThresholdCents'] as int?) ?? 0,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSettingsModel &&
        WeekCalculator.isSameDay(other.startDate, startDate) &&
        other.lowBalanceThresholdCents == lowBalanceThresholdCents;
  }

  @override
  int get hashCode => Object.hash(startDate, lowBalanceThresholdCents);
}
