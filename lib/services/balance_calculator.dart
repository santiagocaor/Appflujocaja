import '../core/utils/week_calculator.dart';
import '../models/account_model.dart';
import '../models/transaction_model.dart';

/// Resumen financiero calculado para una semana (lunes a domingo).
class WeeklyBalanceSummary {
  const WeeklyBalanceSummary({
    required this.week,
    required this.openingBalanceCents,
    required this.totalIncomeCents,
    required this.totalExpenseCents,
    required this.totalTransferCents,
  });

  final WeekRange week;
  final int openingBalanceCents;
  final int totalIncomeCents;
  final int totalExpenseCents;

  /// Informativo: las transferencias no afectan ingresos, gastos ni saldo global.
  final int totalTransferCents;

  int get netFlowCents => totalIncomeCents - totalExpenseCents;

  int get closingBalanceCents => openingBalanceCents + netFlowCents;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WeeklyBalanceSummary &&
        other.week == week &&
        other.openingBalanceCents == openingBalanceCents &&
        other.totalIncomeCents == totalIncomeCents &&
        other.totalExpenseCents == totalExpenseCents &&
        other.totalTransferCents == totalTransferCents;
  }

  @override
  int get hashCode => Object.hash(
    week,
    openingBalanceCents,
    totalIncomeCents,
    totalExpenseCents,
    totalTransferCents,
  );
}

/// Motor puro para calcular saldos semanales con arrastre continuo (rollover),
/// saldo real a hoy y saldo proyectado a una fecha.
class BalanceCalculator {
  const BalanceCalculator._();

  /// Saldo global inicial = suma de los saldos iniciales de todas las cuentas
  /// (incluyendo deudas en negativo como la Tarjeta de Crédito).
  static int globalInitialBalance(List<AccountModel> accounts) {
    var total = 0;
    for (final account in accounts) {
      total += account.initialBalanceCents;
    }
    return total;
  }

  /// Calcula el flujo y arrastre de saldos semana a semana de forma continua
  /// desde la semana de [startDate] hasta la semana de [throughDate] (inclusive).
  ///
  /// Reglas:
  /// - Movimientos con fecha anterior al lunes de [startDate] se ignoran.
  /// - `income` suma, `expense` resta, `transfer` NO altera el saldo global.
  /// - `Saldo Final(N) = Saldo Inicial(N) + Ingresos(N) - Gastos(N)`.
  /// - `Saldo Inicial(N+1) = Saldo Final(N)` sin interrupciones entre meses/años.
  static Map<String, WeeklyBalanceSummary> calculateWeeklyBalances({
    required List<AccountModel> accounts,
    required DateTime startDate,
    required DateTime throughDate,
    required List<TransactionModel> transactions,
  }) {
    final normalizedStart = WeekCalculator.startOfMonthBoundedWeek(startDate);
    final normalizedEnd = WeekCalculator.startOfMonthBoundedWeek(throughDate);

    if (WeekCalculator.compareDates(normalizedEnd, normalizedStart) < 0) {
      return const <String, WeeklyBalanceSummary>{};
    }

    final weeks = WeekCalculator.weeksBetween(normalizedStart, normalizedEnd);

    // Agrupa totales por clave de inicio de tramo semanal acotado al mes.
    final incomeByWeek = <String, int>{};
    final expenseByWeek = <String, int>{};
    final transferByWeek = <String, int>{};

    for (final tx in transactions) {
      if (WeekCalculator.compareDates(tx.date, normalizedStart) < 0) {
        continue;
      }
      final txPeriodStart = WeekCalculator.startOfMonthBoundedWeek(tx.date);
      if (WeekCalculator.compareDates(txPeriodStart, normalizedEnd) > 0) {
        continue;
      }
      final weekKey = WeekCalculator.toIsoDate(txPeriodStart);
      switch (tx.type) {
        case TransactionType.income:
          incomeByWeek[weekKey] = (incomeByWeek[weekKey] ?? 0) + tx.amountCents;
        case TransactionType.expense:
          expenseByWeek[weekKey] =
              (expenseByWeek[weekKey] ?? 0) + tx.amountCents;
        case TransactionType.transfer:
          transferByWeek[weekKey] =
              (transferByWeek[weekKey] ?? 0) + tx.amountCents;
      }
    }

    final result = <String, WeeklyBalanceSummary>{};
    var runningBalance = globalInitialBalance(accounts);

    for (final week in weeks) {
      final key = week.key;
      final income = incomeByWeek[key] ?? 0;
      final expense = expenseByWeek[key] ?? 0;
      final transfer = transferByWeek[key] ?? 0;

      final summary = WeeklyBalanceSummary(
        week: week,
        openingBalanceCents: runningBalance,
        totalIncomeCents: income,
        totalExpenseCents: expense,
        totalTransferCents: transfer,
      );

      result[key] = summary;
      runningBalance = summary.closingBalanceCents;
    }

    return result;
  }

  /// Saldo Real Hoy = saldos iniciales + movimientos REALIZADOS con fecha
  /// entre el lunes de [startDate] y [asOfDate] (inclusive).
  static int calculateRealBalanceAsOf({
    required List<AccountModel> accounts,
    required DateTime startDate,
    required List<TransactionModel> transactions,
    required DateTime asOfDate,
  }) {
    final normalizedStart = WeekCalculator.startOfMonthBoundedWeek(startDate);
    final limit = WeekCalculator.dateOnly(asOfDate);
    var balance = globalInitialBalance(accounts);

    for (final tx in transactions) {
      if (tx.status != TransactionStatus.actual) continue;
      if (WeekCalculator.compareDates(tx.date, normalizedStart) < 0 ||
          WeekCalculator.compareDates(tx.date, limit) > 0) {
        continue;
      }
      if (tx.type == TransactionType.income) {
        balance += tx.amountCents;
      } else if (tx.type == TransactionType.expense) {
        balance -= tx.amountCents;
      }
    }
    return balance;
  }

  /// Saldo Proyectado = saldos iniciales + todos los movimientos (Realizados y
  /// Proyectados) entre el lunes de [startDate] y [asOfDate] (inclusive).
  static int calculateProjectedBalanceAsOf({
    required List<AccountModel> accounts,
    required DateTime startDate,
    required List<TransactionModel> transactions,
    required DateTime asOfDate,
  }) {
    final normalizedStart = WeekCalculator.startOfMonthBoundedWeek(startDate);
    final limit = WeekCalculator.dateOnly(asOfDate);
    var balance = globalInitialBalance(accounts);

    for (final tx in transactions) {
      if (WeekCalculator.compareDates(tx.date, normalizedStart) < 0 ||
          WeekCalculator.compareDates(tx.date, limit) > 0) {
        continue;
      }
      if (tx.type == TransactionType.income) {
        balance += tx.amountCents;
      } else if (tx.type == TransactionType.expense) {
        balance -= tx.amountCents;
      }
    }
    return balance;
  }

  /// Calcula el saldo individual de cada cuenta a la fecha [asOfDate] (inclusive).
  ///
  /// - Si [onlyActual] es `true` (por defecto), solo cuenta movimientos realizados.
  /// - `income` suma en `accountId`; `expense` resta en `accountId`.
  /// - `transfer` resta de `accountId` (origen) y suma en `destinationAccountId`
  ///   (destino), por lo que la suma global de cuentas se mantiene idéntica.
  static Map<String, int> calculateAccountBalancesAsOf({
    required List<AccountModel> accounts,
    required DateTime startDate,
    required List<TransactionModel> transactions,
    required DateTime asOfDate,
    bool onlyActual = true,
  }) {
    final normalizedStart = WeekCalculator.startOfMonthBoundedWeek(startDate);
    final limit = WeekCalculator.dateOnly(asOfDate);
    final balances = <String, int>{
      for (final account in accounts) account.id: account.initialBalanceCents,
    };

    for (final tx in transactions) {
      if (onlyActual && tx.status != TransactionStatus.actual) continue;
      if (WeekCalculator.compareDates(tx.date, normalizedStart) < 0 ||
          WeekCalculator.compareDates(tx.date, limit) > 0) {
        continue;
      }

      switch (tx.type) {
        case TransactionType.income:
          if (balances.containsKey(tx.accountId)) {
            balances[tx.accountId] = balances[tx.accountId]! + tx.amountCents;
          }
        case TransactionType.expense:
          if (balances.containsKey(tx.accountId)) {
            balances[tx.accountId] = balances[tx.accountId]! - tx.amountCents;
          }
        case TransactionType.transfer:
          if (balances.containsKey(tx.accountId)) {
            balances[tx.accountId] = balances[tx.accountId]! - tx.amountCents;
          }
          final destId = tx.destinationAccountId;
          if (destId != null && balances.containsKey(destId)) {
            balances[destId] = balances[destId]! + tx.amountCents;
          }
      }
    }

    return balances;
  }
}
