import 'dart:convert';
import 'dart:io';

import 'package:app_flujocaja/models/account_model.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/repositories/cash_flow_repository.dart';
import 'package:app_flujocaja/repositories/hive_cash_flow_repository.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/backup_service.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';

void main() {
  final today = DateTime(2026, 12, 14);
  CashFlowSnapshot seed() =>
      MockSeedService.createSeedData(referenceToday: today);

  group('Editar "esta y las siguientes" sobre una ocurrencia Realizada', () {
    test('conserva Realizada solo en esa ocurrencia; las futuras siguen '
        'con el estado por defecto de la serie', () async {
      final data = seed();
      final container = ProviderContainer(
        overrides: <Override>[
          todayProvider.overrideWithValue(today),
          cashFlowRepositoryProvider.overrideWithValue(
            InMemoryCashFlowRepository(initialData: data),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(cashFlowDataProvider.future);
      final notifier = container.read(cashFlowDataProvider.notifier);

      final rule = RecurringRuleModel(
        id: 'rule_status',
        type: TransactionType.expense,
        startDate: DateTime(2027, 1, 4),
        frequency: RecurrenceFrequency.weekly,
        amountCents: 1000,
        description: 'Serie',
        accountId: data.accounts.first.id,
        conceptId: data.concepts.first.id,
      );
      await notifier.addRecurringRule(rule);

      // Marcar Realizada la ocurrencia del 18 Ene.
      final instance = container
          .read(recurrenceEngineProvider)
          .generateInstances(
            rules: <RecurringRuleModel>[rule],
            exceptions: const <RecurrenceExceptionModel>[],
            rangeStart: DateTime(2027, 1, 18),
            rangeEnd: DateTime(2027, 1, 18),
          )
          .single;
      await notifier.toggleTransactionStatus(instance);

      // Editar desde el 18 Ene subiendo el monto; la serie nueva es Proyectada
      // (lo que ahora propone el formulario: el estado por defecto de la serie).
      final newRule = rule.copyWith(
        id: 'rule_status_new',
        startDate: DateTime(2027, 1, 18),
        amountCents: 2000,
      );
      await notifier.editRecurringThisAndFollowing(
        originalRule: rule,
        occurrenceOriginalDate: DateTime(2027, 1, 18),
        newRule: newRule,
      );

      final snapshot = container.read(cashFlowDataProvider).requireValue;
      final generated = container
          .read(recurrenceEngineProvider)
          .generateInstances(
            rules: snapshot.recurringRules
                .where((r) => r.id == newRule.id)
                .toList(),
            exceptions: snapshot.recurrenceExceptions,
            rangeStart: DateTime(2027, 1, 18),
            rangeEnd: DateTime(2027, 2, 8),
          );
      expect(
        <TransactionStatus>[for (final t in generated) t.status],
        <TransactionStatus>[
          TransactionStatus.actual, // 18 Ene: conserva su marca
          TransactionStatus.projected, // 25 Ene
          TransactionStatus.projected, // 1 Feb
          TransactionStatus.projected, // 8 Feb
        ],
      );
      expect(generated.every((t) => t.amountCents == 2000), isTrue);
    });
  });

  group('HiveCashFlowRepository.replaceAll interrumpido', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('flujocaja_replace_');
      Hive.init(tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    Future<void> simulateCrashAfterClear(
      String prefix,
      CashFlowSnapshot target,
    ) async {
      // Estado en disco tras un cierre justo después de vaciar las cajas: la
      // copia pendiente ya escrita y las cajas de datos vacías.
      await Hive.box<String>('${prefix}pending_replace')
          .put('pending_snapshot', BackupService.encodeSnapshot(target));
      for (final name in <String>[
        'settings',
        'accounts',
        'macro_categories',
        'categories',
        'subcategories',
        'concepts',
        'transactions',
        'recurring_rules',
        'recurrence_exceptions',
      ]) {
        await Hive.box<String>('$prefix$name').clear();
      }
    }

    test('al reabrir termina el reemplazo en vez de sembrar datos de '
        'demostración', () async {
      const prefix = 'crash_';
      final repo = await HiveCashFlowRepository.open(
        boxPrefix: prefix,
        seedDataBuilder: seed,
      );
      final original = await repo.loadSnapshot();

      // Lo que el usuario estaba guardando: sin movimientos ni recurrencias.
      final target = original.copyWith(
        transactions: const <TransactionModel>[],
        recurringRules: const <RecurringRuleModel>[],
        recurrenceExceptions: const <RecurrenceExceptionModel>[],
      );
      await simulateCrashAfterClear(prefix, target);
      await repo.close();

      var seeded = false;
      final reopened = await HiveCashFlowRepository.open(
        boxPrefix: prefix,
        seedDataBuilder: () {
          seeded = true;
          return seed();
        },
      );
      final loaded = await reopened.loadSnapshot();

      expect(seeded, isFalse);
      expect(loaded.transactions, isEmpty);
      expect(loaded.recurringRules, isEmpty);
      expect(loaded.settings, target.settings);
      expect(
        loaded.accounts.map((a) => a.id).toSet(),
        target.accounts.map((a) => a.id).toSet(),
      );
      expect(
        Hive.box<String>('${prefix}pending_replace').get('pending_snapshot'),
        isNull,
      );
      await reopened.close();
    });

    test('también recupera un estado sin cuentas (que la importación de '
        'respaldos rechazaría)', () async {
      const prefix = 'crash_empty_';
      final repo = await HiveCashFlowRepository.open(
        boxPrefix: prefix,
        seedDataBuilder: seed,
      );
      final target = (await repo.loadSnapshot()).copyWith(
        accounts: const <AccountModel>[],
        transactions: const <TransactionModel>[],
        recurringRules: const <RecurringRuleModel>[],
        recurrenceExceptions: const <RecurrenceExceptionModel>[],
      );
      await simulateCrashAfterClear(prefix, target);
      await repo.close();

      final reopened = await HiveCashFlowRepository.open(
        boxPrefix: prefix,
        seedDataBuilder: seed,
      );
      final loaded = await reopened.loadSnapshot();
      expect(loaded.accounts, isEmpty);
      expect(loaded.transactions, isEmpty);
      await reopened.close();
    });

    test('un replaceAll completo no deja copia pendiente', () async {
      const prefix = 'clean_';
      final repo = await HiveCashFlowRepository.open(
        boxPrefix: prefix,
        seedDataBuilder: seed,
      );
      await repo.replaceAll(seed());
      expect(
        Hive.box<String>('${prefix}pending_replace').get('pending_snapshot'),
        isNull,
      );
      await repo.close();
    });
  });

  group('BackupService valida referencias al importar', () {
    Map<String, dynamic> exportedData() {
      final root = jsonDecode(
        BackupService.encodeSnapshot(seed()),
      ) as Map<String, dynamic>;
      return root;
    }

    String withData(
      Map<String, dynamic> root,
      void Function(Map<String, dynamic> data) mutate,
    ) {
      mutate(root['data'] as Map<String, dynamic>);
      return jsonEncode(root);
    }

    test('acepta un respaldo íntegro', () {
      expect(
        () => BackupService.parseBackupJson(jsonEncode(exportedData())),
        returnsNormally,
      );
    });

    test('rechaza un movimiento con concepto inexistente', () {
      final raw = withData(exportedData(), (data) {
        final txs = data['transactions'] as List;
        final tx =
            txs.firstWhere((t) => (t as Map)['conceptId'] != null) as Map;
        tx['conceptId'] = 'concepto_que_no_existe';
      });
      expect(
        () => BackupService.parseBackupJson(raw),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message,
            'message',
            contains('concepto inexistente'),
          ),
        ),
      );
    });

    test('rechaza un movimiento con cuenta inexistente', () {
      final raw = withData(exportedData(), (data) {
        ((data['transactions'] as List).first as Map)['accountId'] = 'acc_x';
      });
      expect(
        () => BackupService.parseBackupJson(raw),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('rechaza IDs duplicados', () {
      final raw = withData(exportedData(), (data) {
        final txs = data['transactions'] as List;
        txs.add(Map<String, dynamic>.from(txs.first as Map));
      });
      expect(
        () => BackupService.parseBackupJson(raw),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message,
            'message',
            contains('ID duplicado'),
          ),
        ),
      );
    });

    test('rechaza una excepción de una recurrencia inexistente', () {
      final raw = withData(exportedData(), (data) {
        (data['recurrenceExceptions'] as List).add(
          RecurrenceExceptionModel(
            id: 'exc_huerfana',
            ruleId: 'regla_que_no_existe',
            originalDate: DateTime(2027, 1, 4),
            exceptionType: RecurrenceExceptionType.deleted,
          ).toJson(),
        );
      });
      expect(
        () => BackupService.parseBackupJson(raw),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('rechaza un concepto cuya subcategoría no existe', () {
      final raw = withData(exportedData(), (data) {
        ((data['concepts'] as List).first as Map)['subcategoryId'] = 'sub_x';
      });
      expect(
        () => BackupService.parseBackupJson(raw),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });
}
