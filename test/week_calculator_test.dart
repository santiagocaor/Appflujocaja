import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WeekCalculator - lunes a domingo', () {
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

    test('semanas que cruzan de mes y de año (28 Dic 2026 - 03 Ene 2027)', () {
      final dec28 = DateTime(2026, 12, 28); // Lunes
      final jan01 = DateTime(2027, 1, 1); // Viernes
      final jan03 = DateTime(2027, 1, 3); // Domingo

      expect(WeekCalculator.startOfWeek(dec28), DateTime(2026, 12, 28));
      expect(WeekCalculator.startOfWeek(jan01), DateTime(2026, 12, 28));
      expect(WeekCalculator.startOfWeek(jan03), DateTime(2026, 12, 28));
      expect(WeekCalculator.endOfWeek(jan01), DateTime(2027, 1, 3));

      final week = WeekCalculator.weekOf(jan01);
      expect(week.formatHeaderRange(), '28 Dic-03 Ene');

      // El 1, 2 y 3 de enero de 2027 pertenecen a diciembre 2026 en la matriz.
      expect(WeekCalculator.matrixMonthForDate(jan01), (year: 2026, month: 12));
      expect(WeekCalculator.matrixMonthForDate(jan03), (year: 2026, month: 12));
      expect(
        WeekCalculator.matrixMonthForDate(DateTime(2027, 1, 4)),
        (year: 2027, month: 1),
      );
    });

    test('fechas alrededor de cambios de horario (DST) no se desplazan de día ni generan horas 23:00', () {
      // Fechas típicas de DST en EE.UU. y Europa (marzo y octubre/noviembre)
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

    test('29 de febrero en año bisiesto (2028) y ausencia en años no bisiestos', () {
      expect(WeekCalculator.daysInMonth(2028, 2), 29);
      expect(WeekCalculator.daysInMonth(2026, 2), 28);
      expect(WeekCalculator.daysInMonth(2027, 2), 28);

      final feb29 = DateTime(2028, 2, 29); // Martes
      expect(feb29.month, 2);
      expect(feb29.day, 29);
      expect(WeekCalculator.startOfWeek(feb29), DateTime(2028, 2, 28));
      expect(WeekCalculator.endOfWeek(feb29), DateTime(2028, 3, 5));
      expect(WeekCalculator.addDays(DateTime(2028, 2, 28), 1), DateTime(2028, 2, 29));
      expect(WeekCalculator.addDays(DateTime(2026, 2, 28), 1), DateTime(2026, 3, 1));
    });

    test('meses de la matriz con 4 y 5 semanas; Diciembre 2026 tiene exactamente 4 semanas empezando el 07-Dic', () {
      // Diciembre 2026: 1 Dic es martes -> su lunes es 30 Nov (pertenece a Noviembre)
      final dec2026 = WeekCalculator.weeksForMatrixMonth(2026, 12);
      expect(dec2026.length, 4);
      expect(dec2026[0].start, DateTime(2026, 12, 7));
      expect(dec2026[0].end, DateTime(2026, 12, 13));
      expect(dec2026[0].formatHeaderRange(), '07-13 Dic');

      expect(dec2026[1].start, DateTime(2026, 12, 14));
      expect(dec2026[1].end, DateTime(2026, 12, 20));

      expect(dec2026[2].start, DateTime(2026, 12, 21));
      expect(dec2026[2].end, DateTime(2026, 12, 27));

      expect(dec2026[3].start, DateTime(2026, 12, 28));
      expect(dec2026[3].end, DateTime(2027, 1, 3));
      expect(dec2026[3].formatHeaderRange(), '28 Dic-03 Ene');

      // Noviembre 2026 tiene 5 lunes: 2, 9, 16, 23 y 30 de noviembre
      final nov2026 = WeekCalculator.weeksForMatrixMonth(2026, 11);
      expect(nov2026.length, 5);
      expect(nov2026.first.start, DateTime(2026, 11, 2));
      expect(nov2026.last.start, DateTime(2026, 11, 30));
      expect(nov2026.last.end, DateTime(2026, 12, 6));
      expect(nov2026.last.formatHeaderRange(), '30 Nov-06 Dic');

      // Del 1 al 6 de diciembre de 2026 caen en la última semana de noviembre
      expect(
        WeekCalculator.matrixMonthForDate(DateTime(2026, 12, 1)),
        (year: 2026, month: 11),
      );
      expect(
        WeekCalculator.matrixMonthForDate(DateTime(2026, 12, 6)),
        (year: 2026, month: 11),
      );
    });
  });
}
