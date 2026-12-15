import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:app_flujocaja/models/account_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/services/balance_calculator.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:app_flujocaja/services/recurrence_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BalanceCalculator - arrastre continuo y transferencias', () {
    final accounts = <AccountModel>[
      AccountModel(
        id: 'bank',
        name: 'Banco Principal',
        type: AccountType.bank,
        initialBalanceCents: Money.fromDollars(1000000),
      ),
      AccountModel(
        id: 'card',
        name: 'Tarjeta de Crédito',
        type: AccountType.creditCard,
        initialBalanceCents: Money.fromDollars(-300000),
      ),
      AccountModel(
        id: 'cash',
        name: 'Efectivo',
        type: AccountType.cash,
        initialBalanceCents: Money.fromDollars(100000),
      ),
    ];

    test('arrastra saldos sin interrupciones entre meses y entre años (Nov 2026 -> Ene 2027)', () {
      // Saldo global inicial = 1.000.000 - 300.000 + 100.000 = 800.000
      expect(
        BalanceCalculator.globalInitialBalance(accounts),
        Money.fromDollars(800000),
      );

      final startDate = DateTime(2026, 11, 30); // Lunes (última semana de Nov)
      final throughDate = DateTime(2027, 1, 10); // Domingo (primera semana completa de Ene)

      final transactions = <TransactionModel>[
        // Semana 01-06 Dic 2026: +500k - 200k => neto +300k => cierre 1.100k
        TransactionModel(
          id: 't1',
          type: TransactionType.income,
          date: DateTime(2026, 12, 1),
          amountCents: Money.fromDollars(500000),
          description: 'Pago parcial',
          status: TransactionStatus.actual,
          accountId: 'bank',
          conceptId: 'sub_inc',
        ),
        TransactionModel(
          id: 't2',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 4),
          amountCents: Money.fromDollars(200000),
          description: 'Gasto tarjeta',
          status: TransactionStatus.actual,
          accountId: 'card',
          conceptId: 'sub_exp',
        ),
        // Semana 01-03 Ene 2027 (ya pertenece a enero, NO a diciembre): -1.300k => cierre -200k
        TransactionModel(
          id: 't3',
          type: TransactionType.expense,
          date: DateTime(2027, 1, 2),
          amountCents: Money.fromDollars(1300000),
          description: 'Alquiler enero',
          status: TransactionStatus.projected,
          accountId: 'bank',
          conceptId: 'sub_exp',
        ),
        // Semana 04-10 Ene 2027: +600k => cierre +400k
        TransactionModel(
          id: 't4',
          type: TransactionType.income,
          date: DateTime(2027, 1, 5),
          amountCents: Money.fromDollars(600000),
          description: 'Ingreso enero',
          status: TransactionStatus.projected,
          accountId: 'bank',
          conceptId: 'sub_inc',
        ),
      ];

      final weekly = BalanceCalculator.calculateWeeklyBalances(
        accounts: accounts,
        startDate: startDate,
        throughDate: throughDate,
        transactions: transactions,
      );

      final wNov30 = weekly['2026-11-30']!;
      final wDec01 = weekly['2026-12-01']!;
      final wDec07 = weekly['2026-12-07']!;
      final wDec28 = weekly['2026-12-28']!;
      final wJan01 = weekly['2027-01-01']!;
      final wJan04 = weekly['2027-01-04']!;

      // 30 Nov queda sin movimientos -> cierra en 800k
      expect(wNov30.openingBalanceCents, Money.fromDollars(800000));
      expect(wNov30.closingBalanceCents, Money.fromDollars(800000));

      // 01-06 Dic recibe +500k - 200k -> cierra en 1.100k
      expect(wDec01.openingBalanceCents, wNov30.closingBalanceCents);
      expect(wDec01.closingBalanceCents, Money.fromDollars(1100000));

      // Arrastre intacto dentro de diciembre
      expect(wDec07.openingBalanceCents, wDec01.closingBalanceCents);
      expect(wDec07.closingBalanceCents, Money.fromDollars(1100000));

      // 28-31 Dic corta el 31 Dic -> NO incluye el alquiler del 2 de enero
      expect(wDec28.openingBalanceCents, Money.fromDollars(1100000));
      expect(wDec28.totalExpenseCents, 0);
      expect(wDec28.closingBalanceCents, Money.fromDollars(1100000));

      // 01-03 Ene recibe el alquiler del 2 de enero y hereda el cierre del 31 Dic
      expect(wJan01.openingBalanceCents, wDec28.closingBalanceCents);
      expect(wJan01.totalExpenseCents, Money.fromDollars(1300000));
      expect(wJan01.closingBalanceCents, Money.fromDollars(-200000));

      // Arrastre intacto hacia 04-10 Ene
      expect(wJan04.openingBalanceCents, wJan01.closingBalanceCents);
      expect(wJan04.closingBalanceCents, Money.fromDollars(400000));
    });

    test('las transferencias se registran informativamente pero NO cambian ingresos, gastos ni saldo global', () {
      final startDate = DateTime(2026, 12, 7);
      final transactions = <TransactionModel>[
        TransactionModel(
          id: 'tr_1',
          type: TransactionType.transfer,
          date: DateTime(2026, 12, 10),
          amountCents: Money.fromDollars(450000),
          description: 'Pago tarjeta de crédito',
          status: TransactionStatus.actual,
          accountId: 'bank',
          destinationAccountId: 'card',
        ),
      ];

      final weekly = BalanceCalculator.calculateWeeklyBalances(
        accounts: accounts,
        startDate: startDate,
        throughDate: DateTime(2026, 12, 13),
        transactions: transactions,
      );

      final summary = weekly['2026-12-07']!;
      expect(summary.totalIncomeCents, 0);
      expect(summary.totalExpenseCents, 0);
      expect(summary.netFlowCents, 0);
      expect(summary.totalTransferCents, Money.fromDollars(450000));
      expect(summary.closingBalanceCents, summary.openingBalanceCents);
    });

    test('Saldo Real Hoy solo cuenta realizados hasta hoy y Saldo Proyectado incluye proyectados', () {
      final startDate = DateTime(2026, 12, 7);
      final today = DateTime(2026, 12, 14);
      final txs = <TransactionModel>[
        TransactionModel(
          id: 'a1',
          type: TransactionType.income,
          date: DateTime(2026, 12, 10),
          amountCents: Money.fromDollars(200000),
          description: 'Realizado pasado',
          status: TransactionStatus.actual,
          accountId: 'bank',
          conceptId: 's1',
        ),
        TransactionModel(
          id: 'p1',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 12),
          amountCents: Money.fromDollars(100000),
          description: 'Proyectado vencido',
          status: TransactionStatus.projected,
          accountId: 'bank',
          conceptId: 's2',
        ),
        TransactionModel(
          id: 'p2',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 20),
          amountCents: Money.fromDollars(300000),
          description: 'Proyectado futuro',
          status: TransactionStatus.projected,
          accountId: 'bank',
          conceptId: 's2',
        ),
      ];

      // Saldo Real Hoy = 800k + 200k = 1.000k (ignora proyectados)
      expect(
        BalanceCalculator.calculateRealBalanceAsOf(
          accounts: accounts,
          startDate: startDate,
          transactions: txs,
          asOfDate: today,
        ),
        Money.fromDollars(1000000),
      );

      // Saldo Proyectado a 20 Dic = 800k + 200k - 100k - 300k = 600k
      expect(
        BalanceCalculator.calculateProjectedBalanceAsOf(
          accounts: accounts,
          startDate: startDate,
          transactions: txs,
          asOfDate: DateTime(2026, 12, 20),
        ),
        Money.fromDollars(600000),
      );
    });

    test('MockSeedService incluye al menos una semana futura con Saldo Final < 0 para alerta', () {
      final refToday = DateTime(2026, 12, 14);
      final snapshot = MockSeedService.createSeedData(referenceToday: refToday);
      const engine = RecurrenceEngine();
      final endHorizon = WeekCalculator.addDays(refToday, 42);

      final recurring = engine.generateInstances(
        rules: snapshot.recurringRules,
        exceptions: snapshot.recurrenceExceptions,
        rangeStart: snapshot.settings.startDate,
        rangeEnd: endHorizon,
      );

      final summaries = BalanceCalculator.calculateWeeklyBalances(
        accounts: snapshot.accounts,
        startDate: snapshot.settings.startDate,
        throughDate: endHorizon,
        transactions: <TransactionModel>[...snapshot.transactions, ...recurring],
      );

      final futureNegativeWeeks = summaries.values.where(
        (s) =>
            WeekCalculator.compareDates(s.week.end, refToday) >= 0 &&
            s.closingBalanceCents < snapshot.settings.lowBalanceThresholdCents,
      );

      expect(futureNegativeWeeks, isNotEmpty);
    });
  });
}
