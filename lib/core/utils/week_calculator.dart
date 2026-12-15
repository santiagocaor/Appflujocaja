/// Utilidades puras de calendario para fechas sin hora, ciclo semanal estricto
/// de lunes a domingo y agrupación por "mes de la matriz".
///
/// Regla crítica: nunca se utiliza [Duration] para sumar o restar días porque
/// en fechas con cambio de horario (DST) puede desplazar la fecha un día.
/// Toda aritmética usa constructores de calendario `DateTime(y, m, d + n)`.
class WeekCalculator {
  const WeekCalculator._();

  static const List<String> _shortMonthsEs = <String>[
    'Ene',
    'Feb',
    'Mar',
    'Abr',
    'May',
    'Jun',
    'Jul',
    'Ago',
    'Sep',
    'Oct',
    'Nov',
    'Dic',
  ];

  static const List<String> _fullMonthsEs = <String>[
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  /// Normaliza una fecha eliminando hora, minutos, segundos y zona horaria.
  static DateTime dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  /// Devuelve la fecha de hoy sin hora.
  static DateTime today() => dateOnly(DateTime.now());

  /// Suma (o resta si es negativo) días usando aritmética de calendario pura.
  static DateTime addDays(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);

  /// Diferencia exacta en días calendario entre [from] y [to].
  /// Usa fechas UTC para evitar cualquier desviación por cambio de horario (DST).
  static int daysBetween(DateTime from, DateTime to) {
    final utcFrom = DateTime.utc(from.year, from.month, from.day);
    final utcTo = DateTime.utc(to.year, to.month, to.day);
    return utcTo.difference(utcFrom).inDays;
  }

  /// Devuelve `true` si ambas fechas corresponden al mismo año, mes y día.
  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Compara dos fechas ignorando la hora: negativo si [a] < [b], 0 si iguales.
  static int compareDates(DateTime a, DateTime b) {
    if (a.year != b.year) return a.year.compareTo(b.year);
    if (a.month != b.month) return a.month.compareTo(b.month);
    return a.day.compareTo(b.day);
  }

  /// Devuelve la cantidad de días reales del mes (soporta años bisiestos).
  static int daysInMonth(int year, int month) =>
      DateTime(year, month + 1, 0).day;

  /// Devuelve el lunes de la semana a la que pertenece [date].
  /// En Dart: `DateTime.monday == 1`, ..., `DateTime.sunday == 7`.
  static DateTime startOfWeek(DateTime date) =>
      DateTime(date.year, date.month, date.day - (date.weekday - 1));

  /// Devuelve el domingo de la semana a la que pertenece [date].
  static DateTime endOfWeek(DateTime date) {
    final monday = startOfWeek(date);
    return DateTime(monday.year, monday.month, monday.day + 6);
  }

  /// Devuelve el rango [WeekRange] (lunes a domingo) que contiene a [date].
  static WeekRange weekOf(DateTime date, {int weekIndexInMonth = 0}) {
    final monday = startOfWeek(date);
    return WeekRange(
      start: monday,
      end: DateTime(monday.year, monday.month, monday.day + 6),
      weekIndexInMonth: weekIndexInMonth,
    );
  }

  /// Devuelve las 4 o 5 semanas que pertenecen al "mes de la matriz" indicado.
  ///
  /// Una semana pertenece al mes en el que cae su **lunes**, aunque su domingo
  /// caiga en el mes siguiente.
  static List<WeekRange> weeksForMatrixMonth(int year, int month) {
    final firstOfMonth = DateTime(year, month, 1);
    final daysUntilFirstMonday = firstOfMonth.weekday == DateTime.monday
        ? 0
        : 8 - firstOfMonth.weekday;

    var currentMonday = DateTime(year, month, 1 + daysUntilFirstMonday);
    final weeks = <WeekRange>[];
    var index = 1;

    while (currentMonday.year == year && currentMonday.month == month) {
      weeks.add(
        WeekRange(
          start: currentMonday,
          end: DateTime(
            currentMonday.year,
            currentMonday.month,
            currentMonday.day + 6,
          ),
          weekIndexInMonth: index,
        ),
      );
      currentMonday = DateTime(
        currentMonday.year,
        currentMonday.month,
        currentMonday.day + 7,
      );
      index++;
    }

    return weeks;
  }

  /// Devuelve el (año, mes) del "mes de la matriz" al que pertenece [date].
  static ({int year, int month}) matrixMonthForDate(DateTime date) {
    final monday = startOfWeek(date);
    return (year: monday.year, month: monday.month);
  }

  /// Genera todas las semanas contiguas desde la semana de [from] hasta la
  /// semana de [to] (ambas inclusive). Si [to] < [from], devuelve lista vacía.
  static List<WeekRange> weeksBetween(DateTime from, DateTime to) {
    final startMonday = startOfWeek(from);
    final endMonday = startOfWeek(to);
    if (compareDates(endMonday, startMonday) < 0) {
      return const <WeekRange>[];
    }

    final result = <WeekRange>[];
    var current = startMonday;
    while (compareDates(current, endMonday) <= 0) {
      result.add(
        WeekRange(
          start: current,
          end: DateTime(current.year, current.month, current.day + 6),
        ),
      );
      current = DateTime(current.year, current.month, current.day + 7);
    }
    return result;
  }

  /// Fecha sugerida al agregar un movimiento dentro de una semana:
  /// hoy si cae en esa semana, o el lunes de esa semana en caso contrario.
  static DateTime defaultDateForWeek(WeekRange week, {DateTime? referenceToday}) {
    final todayDate = dateOnly(referenceToday ?? DateTime.now());
    if (week.contains(todayDate)) {
      return todayDate;
    }
    return week.start;
  }

  /// Serializa una fecha en formato ISO de solo fecha `YYYY-MM-DD`.
  static String toIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Parsea una cadena `YYYY-MM-DD` (o ISO con hora) a fecha sin hora.
  static DateTime parseIsoDate(String raw) {
    final datePart = raw.split('T').first;
    final parts = datePart.split('-');
    if (parts.length != 3) {
      throw FormatException('Formato de fecha inválido: $raw');
    }
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  /// Nombre del mes en español con inicial mayúscula (ej. `Diciembre 2026`).
  static String formatMatrixMonthTitle(int year, int month) =>
      '${_fullMonthsEs[month - 1]} $year';

  /// Abreviatura del mes en español (ej. `Dic`).
  static String shortMonthName(int month) => _shortMonthsEs[month - 1];

  /// Formatea una fecha corta en español (ej. `07 Dic 2026`).
  static String formatShortDate(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    return '$d ${shortMonthName(date.month)} ${date.year}';
  }

  /// Formatea día y mes (ej. `07 Dic`).
  static String formatDayMonth(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    return '$d ${shortMonthName(date.month)}';
  }
}

/// Representa una semana estricta de lunes ([start]) a domingo ([end]).
class WeekRange {
  const WeekRange({
    required this.start,
    required this.end,
    this.weekIndexInMonth = 0,
  });

  /// Lunes de la semana (siempre sin hora).
  final DateTime start;

  /// Domingo de la semana (siempre sin hora).
  final DateTime end;

  /// Índice 1-based dentro del mes de la matriz (1..5), o 0 si no aplica.
  final int weekIndexInMonth;

  /// Clave estable basada en la fecha del lunes (`YYYY-MM-DD`).
  String get key => WeekCalculator.toIsoDate(start);

  /// Indica si [date] (sin hora) cae dentro de esta semana (inclusive).
  bool contains(DateTime date) {
    return WeekCalculator.compareDates(date, start) >= 0 &&
        WeekCalculator.compareDates(date, end) <= 0;
  }

  /// Etiqueta de rango para encabezado de columna:
  /// - Mismo mes: `07-13 Dic`
  /// - Cruce de mes o año: `28 Dic-03 Ene`
  String formatHeaderRange() {
    final startDay = start.day.toString().padLeft(2, '0');
    final endDay = end.day.toString().padLeft(2, '0');
    final startMonth = WeekCalculator.shortMonthName(start.month);
    final endMonth = WeekCalculator.shortMonthName(end.month);

    if (start.month == end.month && start.year == end.year) {
      return '$startDay-$endDay $startMonth';
    }
    return '$startDay $startMonth-$endDay $endMonth';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WeekRange &&
        WeekCalculator.isSameDay(other.start, start) &&
        WeekCalculator.isSameDay(other.end, end);
  }

  @override
  int get hashCode => Object.hash(start.year, start.month, start.day);

  @override
  String toString() =>
      'WeekRange(${WeekCalculator.toIsoDate(start)} .. ${WeekCalculator.toIsoDate(end)})';
}
