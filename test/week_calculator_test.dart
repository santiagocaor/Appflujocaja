import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WeekCalculator - lunes a domingo con corte por mes calendario', () {
    test('cualquier día de la semana (lunes a domingo, incluido weekday == 7) devuelve el lunes correcto', () {
      // Semana del lunes 7 al domingo 13 de diciembre de 2026
      final expectedMonday = DateTime(2026, 12, 7);
      final expectedSunday = DateTime(2026, 12, 13);

      for (var offset = 0; offset < 7; offset++) {
        final day = DateTime(2026, 12, 7 + offset, 18, 45, 30);
        final start = WeekCalculator.startOfWeek(day);
        final end = WeekCalculator.endOfWeek(day);

        expect(start, expectedMonday, reason: 'Falló para weekday=${day.weekday}');
        expect(start.weekday, DateTime.monday);
        expect(start.hour, 0);
        expect(start.minute, 0);

        expect(end, expectedSunday);
        expect(end.weekday, DateTime.sunday);
        expect(end.hour, 0);
      }

      // Verificación explícita de domingo (weekday == 7)
      final sunday = DateTime(2026, 12, 13);
      expect(sunday.weekday, 7);
      expect(WeekCalculator.startOfWeek(sunday), DateTime(2026, 12, 7));
    });

    test('corta el 31 de diciembre y arranca enero el 1 sin mezclar meses (28-31 Dic y 01-03 Ene)', () {
      final dec28 = DateTime(2026, 12, 28); // Lunes
      final dec31 = DateTime(2026, 12, 31); // Jueves
      final jan01 = DateTime(2027, 1, 1); // Viernes
      final jan03 = DateTime(2027, 1, 3); // Domingo

      final lastWeekDec = WeekCalculator.weekOf(dec31);
      expect(lastWeekDec.start, dec28);
      expect(lastWeekDec.end, dec31);
      expect(lastWeekDec.formatHeaderRange(), '28-31 Dic');

      final firstWeekJan = WeekCalculator.weekOf(jan01);
      expect(firstWeekJan.start, jan01);
      expect(firstWeekJan.end, jan03);
      expect(firstWeekJan.formatHeaderRange(), '01-03 Ene');

      // El 1, 2 y 3 de enero de 2027 pertenecen a Enero 2027, nunca a Diciembre 2026.
      expect(WeekCalculator.matrixMonthForDate(dec31), (year: 2026, month: 12));
      expect(WeekCalculator.matrixMonthForDate(jan01), (year: 2027, month: 1));
      expect(WeekCalculator.matrixMonthForDate(jan03), (year: 2027, month: 1));
    });

    test('fechas alrededor de cambios de horario (DST) no se desplazan de día ni generan horas 23:00', () {
      final dstDates = <DateTime>[
        DateTime(2026, 3, 7), // Antes de spring-forward US (8 Mar 2026)
        DateTime(2026, 3, 28), // Antes de spring-forward EU (29 Mar 2026)
        DateTime(2026, 10, 24), // Antes de fall-back EU (25 Oct 2026)
        DateTime(2026, 10, 31), // Antes de fall-back US (1 Nov 2026)
      ];

      for (final base in dstDates) {
        final plusOne = WeekCalculator.addDays(base, 1);
        final plusSeven = WeekCalculator.addDays(base, 7);
        final backToBase = WeekCalculator.addDays(plusSeven, -7);

        expect(plusOne.hour, 0);
        expect(plusOne.minute, 0);
        expect(plusSeven.hour, 0);
        expect(plusSeven.minute, 0);
        expect(WeekCalculator.daysBetween(base, plusOne), 1);
        expect(WeekCalculator.daysBetween(base, plusSeven), 7);
        expect(backToBase, base);
      }
    });

    test('29 de febrero en año bisiesto (2028) y corte al 28/29 de febrero', () {
      expect(WeekCalculator.daysInMonth(2028, 2), 29);
      expect(WeekCalculator.daysInMonth(2026, 2), 28);
      expect(WeekCalculator.daysInMonth(2027, 2), 28);

      final feb29 = DateTime(2028, 2, 29); // Martes
      expect(WeekCalculator.startOfMonthBoundedWeek(feb29), DateTime(2028, 2, 28));
      expect(WeekCalculator.endOfMonthBoundedWeek(feb29), DateTime(2028, 2, 29));
      expect(WeekCalculator.weekOf(feb29).formatHeaderRange(), '28-29 Feb');
      expect(WeekCalculator.addDays(DateTime(2028, 2, 28), 1), DateTime(2028, 2, 29));
      expect(WeekCalculator.addDays(DateTime(2026, 2, 28), 1), DateTime(2026, 3, 1));
    });

    test('Diciembre 2026, Enero 2027, Noviembre 2026 (inicio en domingo) y Febrero 2027 (4 semanas exactas)', () {
      // Diciembre 2026: 1 Dic (mar) .. 31 Dic (jue) -> 5 tramos exactos
      final dec2026 = WeekCalculator.weeksForMatrixMonth(2026, 12);
      expect(dec2026.map((w) => w.formatHeaderRange()).toList(), <String>[
        '01-06 Dic',
        '07-13 Dic',
        '14-20 Dic',
        '21-27 Dic',
        '28-31 Dic',
      ]);

      // Enero 2027: 1 Ene (vie) .. 31 Ene (dom) -> 5 tramos exactos
      final jan2027 = WeekCalculator.weeksForMatrixMonth(2027, 1);
      expect(jan2027.map((w) => w.formatHeaderRange()).toList(), <String>[
        '01-03 Ene',
        '04-10 Ene',
        '11-17 Ene',
        '18-24 Ene',
        '25-31 Ene',
      ]);

      // Noviembre 2026: 1 Nov es domingo y 30 Nov es lunes -> tramos de 1 día en extremos
      final nov2026 = WeekCalculator.weeksForMatrixMonth(2026, 11);
      expect(nov2026.first.formatHeaderRange(), '01 Nov');
      expect(nov2026.last.formatHeaderRange(), '30 Nov');
      expect(nov2026.length, 6);

      // Febrero 2027: 1 Feb es lunes y 28 Feb es domingo -> 4 semanas exactas
      final feb2027 = WeekCalculator.weeksForMatrixMonth(2027, 2);
      expect(feb2027.map((w) => w.formatHeaderRange()).toList(), <String>[
        '01-07 Feb',
        '08-14 Feb',
        '15-21 Feb',
        '22-28 Feb',
      ]);
    });
  });
}
