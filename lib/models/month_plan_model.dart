import '../core/utils/week_calculator.dart';

/// Foto ("línea base") del flujo de caja de un mes calendario, tomada en un
/// momento dado para comparar después lo planeado contra lo real.
///
/// Guarda, por Concepto y por tramo semanal del mes (`WeekRange.key`), la suma
/// en centavos de todos los movimientos (proyectados y realizados, incluidas
/// las ocurrencias de recurrencias) que había en ese momento. Editar o
/// confirmar movimientos después no altera el plan: solo cambia si el usuario
/// lo vuelve a fijar.
class MonthPlanModel {
  MonthPlanModel({
    required this.year,
    required this.month,
    required DateTime capturedOn,
    required Map<String, Map<String, int>> conceptWeekCents,
  }) : capturedOn = WeekCalculator.dateOnly(capturedOn),
       conceptWeekCents = Map<String, Map<String, int>>.unmodifiable({
         for (final entry in conceptWeekCents.entries)
           entry.key: Map<String, int>.unmodifiable(entry.value),
       });

  /// ID estable por mes: `plan_YYYY-MM`. Volver a fijar el plan lo reemplaza.
  static String idFor(int year, int month) {
    final y = year.toString().padLeft(4, '0');
    final m = month.toString().padLeft(2, '0');
    return 'plan_$y-$m';
  }

  final int year;
  final int month;

  /// Día en que se tomó la foto.
  final DateTime capturedOn;

  /// `[conceptId][weekKey]` -> centavos planeados (siempre positivos).
  final Map<String, Map<String, int>> conceptWeekCents;

  String get id => idFor(year, month);

  int centsFor(String conceptId, String weekKey) =>
      conceptWeekCents[conceptId]?[weekKey] ?? 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'year': year,
    'month': month,
    'capturedOn': WeekCalculator.toIsoDate(capturedOn),
    'conceptWeekCents': <String, dynamic>{
      for (final entry in conceptWeekCents.entries)
        entry.key: Map<String, int>.from(entry.value),
    },
  };

  factory MonthPlanModel.fromJson(Map<String, dynamic> json) {
    final rawCells = json['conceptWeekCents'];
    final cells = <String, Map<String, int>>{};
    if (rawCells is Map) {
      for (final entry in rawCells.entries) {
        final weeks = entry.value;
        if (weeks is! Map) continue;
        cells[entry.key as String] = <String, int>{
          for (final w in weeks.entries) w.key as String: w.value as int,
        };
      }
    }
    return MonthPlanModel(
      year: json['year'] as int,
      month: json['month'] as int,
      capturedOn: WeekCalculator.parseIsoDate(json['capturedOn'] as String),
      conceptWeekCents: cells,
    );
  }
}
