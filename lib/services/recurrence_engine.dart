import '../core/utils/week_calculator.dart';
import '../models/recurrence_exception_model.dart';
import '../models/recurring_rule_model.dart';
import '../models/transaction_model.dart';

/// Motor puro que genera instancias virtuales de reglas recurrentes al vuelo
/// para un rango de fechas, aplicando excepciones (`modified` y `deleted`).
class RecurrenceEngine {
  const RecurrenceEngine();

  /// Genera todas las instancias resultantes para las [rules] dadas en el rango
  /// inclusivo `[rangeStart, rangeEnd]`.
  ///
  /// Las instancias generadas nunca se persisten en base de datos; conservan
  /// [TransactionModel.recurringRuleId] y [TransactionModel.originalOccurrenceDate].
  List<TransactionModel> generateInstances({
    required List<RecurringRuleModel> rules,
    required List<RecurrenceExceptionModel> exceptions,
    required DateTime rangeStart,
    required DateTime rangeEnd,
  }) {
    final start = WeekCalculator.dateOnly(rangeStart);
    final end = WeekCalculator.dateOnly(rangeEnd);
    if (WeekCalculator.compareDates(end, start) < 0) {
      return const <TransactionModel>[];
    }

    // Indexa excepciones por (ruleId -> (originalIsoDate -> exception))
    final exceptionsByRule = <String, Map<String, RecurrenceExceptionModel>>{};
    for (final ex in exceptions) {
      final map = exceptionsByRule.putIfAbsent(
        ex.ruleId,
        () => <String, RecurrenceExceptionModel>{},
      );
      map[WeekCalculator.toIsoDate(ex.originalDate)] = ex;
    }

    final result = <TransactionModel>[];

    for (final rule in rules) {
      final ruleExceptions = exceptionsByRule[rule.id];
      result.addAll(
        _generateForSingleRule(
          rule: rule,
          ruleExceptions: ruleExceptions,
          rangeStart: start,
          rangeEnd: end,
        ),
      );
    }

    result.sort((a, b) {
      final dateCmp = WeekCalculator.compareDates(a.date, b.date);
      if (dateCmp != 0) return dateCmp;
      return a.id.compareTo(b.id);
    });

    return result;
  }

  List<TransactionModel> _generateForSingleRule({
    required RecurringRuleModel rule,
    required Map<String, RecurrenceExceptionModel>? ruleExceptions,
    required DateTime rangeStart,
    required DateTime rangeEnd,
  }) {
    // Si una excepción movió una ocurrencia posterior hacia adentro del rango,
    // extendemos el límite de exploración hasta la originalDate más lejana
    // que aterrice dentro del rango.
    var searchLimitEnd = rangeEnd;
    if (ruleExceptions != null) {
      for (final ex in ruleExceptions.values) {
        if (ex.exceptionType == RecurrenceExceptionType.modified &&
            ex.overrideDate != null) {
          final moved = ex.overrideDate!;
          if (WeekCalculator.compareDates(moved, rangeStart) >= 0 &&
              WeekCalculator.compareDates(moved, rangeEnd) <= 0 &&
              WeekCalculator.compareDates(ex.originalDate, searchLimitEnd) >
                  0) {
            searchLimitEnd = ex.originalDate;
          }
        }
      }
    }

    if (rule.endDate != null &&
        WeekCalculator.compareDates(rule.endDate!, searchLimitEnd) < 0) {
      searchLimitEnd = rule.endDate!;
    }

    if (WeekCalculator.compareDates(rule.startDate, searchLimitEnd) > 0) {
      return const <TransactionModel>[];
    }

    final instances = <TransactionModel>[];
    var occurrenceIndex = 0;

    for (final occurrenceDate in _iterateOccurrenceDates(
      rule,
      searchLimitEnd,
    )) {
      if (rule.endDate != null &&
          WeekCalculator.compareDates(occurrenceDate, rule.endDate!) > 0) {
        break;
      }
      if (rule.maxOccurrences != null &&
          occurrenceIndex >= rule.maxOccurrences!) {
        break;
      }
      occurrenceIndex++;

      final dateKey = WeekCalculator.toIsoDate(occurrenceDate);
      final exception = ruleExceptions?[dateKey];

      if (exception != null &&
          exception.exceptionType == RecurrenceExceptionType.deleted) {
        continue;
      }

      final effectiveDate = exception?.overrideDate ?? occurrenceDate;

      if (WeekCalculator.compareDates(effectiveDate, rangeStart) < 0 ||
          WeekCalculator.compareDates(effectiveDate, rangeEnd) > 0) {
        continue;
      }

      final effectiveAmount =
          (exception?.overrideAmountCents != null &&
              exception!.overrideAmountCents! > 0)
          ? exception.overrideAmountCents!
          : rule.amountCents;

      var effectiveAccountId = exception?.overrideAccountId ?? rule.accountId;
      String? effectiveDestAccountId;
      String? effectiveConceptId;

      if (rule.type == TransactionType.transfer) {
        effectiveDestAccountId =
            exception?.overrideDestinationAccountId ??
            rule.destinationAccountId;
        if (effectiveDestAccountId == null ||
            effectiveDestAccountId == effectiveAccountId) {
          effectiveAccountId = rule.accountId;
          effectiveDestAccountId = rule.destinationAccountId;
        }
        effectiveConceptId = null;
      } else {
        effectiveDestAccountId = null;
        effectiveConceptId = exception?.overrideConceptId ?? rule.conceptId;
      }

      instances.add(
        TransactionModel(
          id: 'rec_${rule.id}_$dateKey',
          type: rule.type,
          date: effectiveDate,
          amountCents: effectiveAmount,
          description: exception?.overrideDescription ?? rule.description,
          status: exception?.overrideStatus ?? rule.defaultStatus,
          accountId: effectiveAccountId,
          destinationAccountId: effectiveDestAccountId,
          conceptId: effectiveConceptId,
          recurringRuleId: rule.id,
          originalOccurrenceDate: occurrenceDate,
        ),
      );
    }

    return instances;
  }

  Iterable<DateTime> _iterateOccurrenceDates(
    RecurringRuleModel rule,
    DateTime limitEnd,
  ) sync* {
    switch (rule.frequency) {
      case RecurrenceFrequency.once:
        if (WeekCalculator.compareDates(rule.startDate, limitEnd) <= 0) {
          yield rule.startDate;
        }
        return;

      case RecurrenceFrequency.weekly:
        yield* _iterateFixedStepDays(rule.startDate, 7, limitEnd);
        return;

      case RecurrenceFrequency.biweekly:
        yield* _iterateFixedStepDays(rule.startDate, 14, limitEnd);
        return;

      case RecurrenceFrequency.everyXDays:
        final step = rule.intervalDays;
        if (step == null || step <= 0) return;
        yield* _iterateFixedStepDays(rule.startDate, step, limitEnd);
        return;

      case RecurrenceFrequency.semiMonthly:
        final rawFirst = (rule.dayOfMonth ?? rule.startDate.day).clamp(1, 31);
        final rawSecond =
            (rule.secondDayOfMonth ??
                    (rawFirst <= 15 ? rawFirst + 15 : rawFirst - 15))
                .clamp(1, 31);
        final baseTotalMonths =
            rule.startDate.year * 12 + (rule.startDate.month - 1);
        var monthOffset = 0;

        while (true) {
          final totalMonths = baseTotalMonths + monthOffset;
          final year = totalMonths ~/ 12;
          final month = (totalMonths % 12) + 1;
          final maxDay = WeekCalculator.daysInMonth(year, month);
          final d1 = rawFirst.clamp(1, maxDay);
          final d2 = rawSecond.clamp(1, maxDay);
          final monthDays = <int>{d1, d2}.toList()..sort();
          monthOffset++;

          var passedLimit = false;
          for (final day in monthDays) {
            final candidate = DateTime(year, month, day);
            if (WeekCalculator.compareDates(candidate, rule.startDate) < 0) {
              continue;
            }
            if (WeekCalculator.compareDates(candidate, limitEnd) > 0) {
              passedLimit = true;
              break;
            }
            yield candidate;
          }
          if (passedLimit) break;
          // Protección si el primer día del mes ya excedió limitEnd
          if (WeekCalculator.compareDates(DateTime(year, month, 1), limitEnd) >
              0) {
            break;
          }
        }
        return;

      case RecurrenceFrequency.monthly:
        final targetDay = rule.dayOfMonth ?? rule.startDate.day;
        final baseTotalMonths =
            rule.startDate.year * 12 + (rule.startDate.month - 1);
        var monthOffset = 0;

        while (true) {
          final totalMonths = baseTotalMonths + monthOffset;
          final year = totalMonths ~/ 12;
          final month = (totalMonths % 12) + 1;
          final maxDay = WeekCalculator.daysInMonth(year, month);
          final clampedDay = targetDay.clamp(1, maxDay);
          final candidate = DateTime(year, month, clampedDay);
          monthOffset++;

          if (WeekCalculator.compareDates(candidate, rule.startDate) < 0) {
            continue;
          }
          if (WeekCalculator.compareDates(candidate, limitEnd) > 0) {
            break;
          }
          yield candidate;
        }
        return;
    }
  }

  Iterable<DateTime> _iterateFixedStepDays(
    DateTime startDate,
    int stepDays,
    DateTime limitEnd,
  ) sync* {
    if (stepDays <= 0) return;
    var step = 0;
    while (true) {
      final candidate = WeekCalculator.addDays(startDate, step * stepDays);
      if (WeekCalculator.compareDates(candidate, limitEnd) > 0) {
        break;
      }
      yield candidate;
      step++;
    }
  }
}
