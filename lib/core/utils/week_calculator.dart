/// Utilidades puras de calendario para fechas sin hora, ciclo semanal de lunes
/// a domingo **acotado a los límites de cada mes calendario** (del 1 al último
/// día del mes).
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

  /// Devuelve el lunes calendario de la semana a la que pertenece [date].
  /// En Dart: `DateTime.monday == 1`, ..., `DateTime.sunday == 7`.
  static DateTime startOfWeek(DateTime date) =>
      DateTime(date.year, date.month, date.day - (date.weekday - 1));

  /// Devuelve el domingo calendario de la semana a la que pertenece [date].
  static DateTime endOfWeek(DateTime date) {
    final monday = startOfWeek(date);
    return DateTime(monday.year, monday.month, monday.day + 6);
  }

  /// Devuelve el inicio del tramo semanal acotado al mes calendario de [date]:
  /// el lunes de la semana, o el día `1` del mes si ese lunes cae en el mes anterior.
  static DateTime startOfMonthBoundedWeek(DateTime date) {
    final d = dateOnly(date);
    final monday = startOfWeek(d);
    final firstOfMonth = DateTime(d.year, d.month, 1);
    return compareDates(monday, firstOfMonth) < 0 ? firstOfMonth : monday;
  }

  /// Devuelve el fin del tramo semanal acotado al mes calendario de [date]:
  /// el domingo de la semana, o el último día del mes si ese domingo cae en el mes siguiente.
  static DateTime endOfMonthBoundedWeek(DateTime date) {
    final d = dateOnly(date);
    final sunday = endOfWeek(d);
    final lastOfMonth = DateTime(d.year, d.month, daysInMonth(d.year, d.month));
    return compareDates(sunday, lastOfMonth) > 0 ? lastOfMonth : sunday;
  }

  /// Clave estable (`YYYY-MM-DD` del inicio del tramo semanal acotado al mes)
  /// a la que pertenece [date].
  static String periodKeyForDate(DateTime date) =>
      toIsoDate(startOfMonthBoundedWeek(date));

  /// Devuelve el rango [WeekRange] (lunes a domingo acotado al mes calendario)
  /// que contiene a [date].
  static WeekRange weekOf(DateTime date, {int weekIndexInMonth = 0}) {
    return WeekRange(
      start: startOfMonthBoundedWeek(date),
      end: endOfMonthBoundedWeek(date),
      weekIndexInMonth: weekIndexInMonth,
    );
  }

  /// Devuelve los tramos semanales (lunes a domingo) acotados estrictamente al
  /// mes calendario `[1 .. último día del mes]`.
  ///
  /// Ejemplo Diciembre 2026:
  /// `01-06 Dic`, `07-13 Dic`, `14-20 Dic`, `21-27 Dic`, `28-31 Dic`.
  /// Ejemplo Enero 2027:
  /// `01-03 Ene`, `04-10 Ene`, `11-17 Ene`, `18-24 Ene`, `25-31 Ene`.
  static List<WeekRange> weeksForMatrixMonth(int year, int month) {
    final lastDay = daysInMonth(year, month);
    final lastOfMonth = DateTime(year, month, lastDay);
    var currentStart = DateTime(year, month, 1);

    final weeks = <WeekRange>[];
    var index = 1;

    while (compareDates(currentStart, lastOfMonth) <= 0) {
      final rawSunday = endOfWeek(currentStart);
      final segmentEnd = compareDates(rawSunday, lastOfMonth) > 0
          ? lastOfMonth
          : rawSunday;

      weeks.add(
        WeekRange(
          start: currentStart,
          end: segmentEnd,
          weekIndexInMonth: index,
        ),
      );

      currentStart = addDays(segmentEnd, 1);
      index++;
    }

    return weeks;
  }

  /// Devuelve el (año, mes) calendario al que pertenece [date].
  static ({int year, int month}) matrixMonthForDate(DateTime date) {
    final d = dateOnly(date);
    return (year: d.year, month: d.month);
  }

  /// Genera todos los tramos semanales contiguos (acotados al límite de cada mes)
  /// desde el tramo que contiene a [from] hasta el tramo que contiene a [to]
  /// (ambos inclusive). Si [to] < [from], devuelve lista vacía.
  static List<WeekRange> weeksBetween(DateTime from, DateTime to) {
    if (compareDates(to, from) < 0) {
      return const <WeekRange>[];
    }
    final startSegment = startOfMonthBoundedWeek(from);
    final endSegment = startOfMonthBoundedWeek(to);
    if (compareDates(endSegment, startSegment) < 0) {
      return const <WeekRange>[];
    }

    final result = <WeekRange>[];
    var currentStart = startSegment;
    while (compareDates(currentStart, endSegment) <= 0) {
      final segmentEnd = endOfMonthBoundedWeek(currentStart);
      result.add(WeekRange(start: currentStart, end: segmentEnd));
      currentStart = addDays(segmentEnd, 1);
    }
    return result;
  }

  /// Fecha sugerida al agregar un movimiento dentro de una semana:
  /// hoy si cae en esa semana, o el primer día de esa semana en caso contrario.
  static DateTime defaultDateForWeek(
    WeekRange week, {
    DateTime? referenceToday,
  }) {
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
  /// Valida que el mes y día existan en el calendario (rechaza ej. `2026-02-31`).
  static DateTime parseIsoDate(String raw) {
    final datePart = raw.split('T').first.trim();
    final parts = datePart.split('-');
    if (parts.length != 3) {
      throw FormatException('Formato de fecha inválido: $raw');
    }
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) {
      throw FormatException('Formato de fecha inválido: $raw');
    }
    if (month < 1 || month > 12) {
      throw FormatException('Mes inválido en fecha: $raw');
    }
    final maxDay = daysInMonth(year, month);
    if (day < 1 || day > maxDay) {
      throw FormatException('Día inexistente en calendario: $raw');
    }
    return DateTime(year, month, day);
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

/// Representa un tramo semanal de lunes a domingo acotado al mes calendario
/// ([start] .. [end], ambos dentro del mismo mes).
class WeekRange {
  const WeekRange({
    required this.start,
    required this.end,
    this.weekIndexInMonth = 0,
  });

  /// Inicio del tramo semanal (lunes o día 1 del mes, siempre sin hora).
  final DateTime start;

  /// Fin del tramo semanal (domingo o último día del mes, siempre sin hora).
  final DateTime end;

  /// Índice 1-based dentro del mes calendario (1..6), o 0 si no aplica.
  final int weekIndexInMonth;

  /// Clave estable basada en la fecha de inicio del tramo (`YYYY-MM-DD`).
  String get key => WeekCalculator.toIsoDate(start);

  /// Cantidad de días del tramo (1..7; menos de 7 si está recortado al mes).
  int get dayCount => WeekCalculator.daysBetween(start, end) + 1;

  /// Indica si [date] (sin hora) cae dentro de este tramo (inclusive).
  bool contains(DateTime date) {
    return WeekCalculator.compareDates(date, start) >= 0 &&
        WeekCalculator.compareDates(date, end) <= 0;
  }

  /// Etiqueta de rango para encabezado de columna:
  /// - Un solo día (ej. mes que empieza en domingo o termina en lunes): `01 Nov`
  /// - Mismo mes: `01-06 Dic`, `28-31 Dic`, `01-03 Ene`
  /// - Cruce de mes (respaldo genérico): `28 Dic-03 Ene`
  String formatHeaderRange() {
    final startDay = start.day.toString().padLeft(2, '0');
    final endDay = end.day.toString().padLeft(2, '0');
    final startMonth = WeekCalculator.shortMonthName(start.month);
    final endMonth = WeekCalculator.shortMonthName(end.month);

    if (WeekCalculator.isSameDay(start, end)) {
      return '$startDay $startMonth';
    }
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
  int get hashCode => Object.hash(
    start.year,
    start.month,
    start.day,
    end.year,
    end.month,
    end.day,
  );

  @override
  String toString() =>
      'WeekRange(${WeekCalculator.toIsoDate(start)} .. ${WeekCalculator.toIsoDate(end)})';
}
