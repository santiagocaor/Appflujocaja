import 'dart:convert';
import 'dart:io';

import 'package:app_flujocaja/repositories/hive_cash_flow_repository.dart';
import 'package:app_flujocaja/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';

/// Datos de un respaldo v4 (4 niveles): la Categoría "Vivienda" tiene dos
/// Subcategorías ("Servicios", archivada "Antiguos") y la Categoría "Ocio"
/// una sola. Dos conceptos se llaman igual en Subcategorías distintas.
Map<String, dynamic> v4Data() => <String, dynamic>{
  'settings': <String, dynamic>{
    'startDate': '2026-12-07',
    'lowBalanceThresholdCents': 0,
  },
  'accounts': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'acc_1',
      'name': 'Banco',
      'type': 'bank',
      'initialBalanceCents': 100000,
      'isArchived': false,
    },
  ],
  'macroCategories': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'macro_exp',
      'name': 'Gastos',
      'type': 'expense',
      'colorValue': 0xFF3949AB,
      'iconCodePoint': 0xe318,
      'sortOrder': 0,
      'isArchived': false,
    },
  ],
  'categories': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'cat_home',
      'macroCategoryId': 'macro_exp',
      'name': 'Vivienda',
      'sortOrder': 0,
      'isArchived': false,
    },
    <String, dynamic>{
      'id': 'cat_fun',
      'macroCategoryId': 'macro_exp',
      'name': 'Ocio',
      'sortOrder': 1,
      'isArchived': false,
    },
  ],
  'subcategories': <Map<String, dynamic>>[
    // Orden de la lista distinto del sortOrder: manda el sortOrder.
    <String, dynamic>{
      'id': 'sub_old',
      'categoryId': 'cat_home',
      'name': 'Antiguos',
      'sortOrder': 1,
      'isArchived': true,
    },
    <String, dynamic>{
      'id': 'sub_services',
      'categoryId': 'cat_home',
      'name': 'Servicios',
      'sortOrder': 0,
      'isArchived': false,
    },
    <String, dynamic>{
      'id': 'sub_fun',
      'categoryId': 'cat_fun',
      'name': 'Ocio',
      'sortOrder': 0,
      'isArchived': false,
    },
  ],
  'concepts': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'c_old_internet',
      'subcategoryId': 'sub_old',
      'name': 'Internet',
      'sortOrder': 0,
      'isArchived': false,
    },
    <String, dynamic>{
      'id': 'c_gas',
      'subcategoryId': 'sub_services',
      'name': 'Gas',
      'budgetCents': 5000,
      'budgetPeriod': 'monthly',
      'sortOrder': 1,
      'isArchived': false,
    },
    <String, dynamic>{
      'id': 'c_internet',
      'subcategoryId': 'sub_services',
      'name': 'Internet',
      'sortOrder': 0,
      'isArchived': false,
    },
    <String, dynamic>{
      'id': 'c_cinema',
      'subcategoryId': 'sub_fun',
      'name': 'Cine',
      'sortOrder': 0,
      'isArchived': false,
    },
  ],
  'transactions': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'tx_1',
      'type': 'expense',
      'date': '2026-12-10',
      'amountCents': 4500,
      'description': 'Gas dic',
      'status': 'actual',
      'accountId': 'acc_1',
      'conceptId': 'c_gas',
    },
  ],
  'recurringRules': <Map<String, dynamic>>[],
  'recurrenceExceptions': <Map<String, dynamic>>[],
  'monthPlans': <Map<String, dynamic>>[],
};

void expectCollapsed(List<dynamic> concepts) {
  final byId = <String, dynamic>{for (final c in concepts) c.id as String: c};
  expect(
    byId.keys,
    containsAll(<String>['c_old_internet', 'c_gas', 'c_internet', 'c_cinema']),
  );

  // Los conceptos suben a la Categoría de su antigua Subcategoría.
  expect(byId['c_gas'].categoryId, 'cat_home');
  expect(byId['c_internet'].categoryId, 'cat_home');
  expect(byId['c_old_internet'].categoryId, 'cat_home');
  expect(byId['c_cinema'].categoryId, 'cat_fun');

  // Orden: Subcategoría (sortOrder) y luego Concepto (sortOrder).
  expect(byId['c_internet'].sortOrder, 0);
  expect(byId['c_gas'].sortOrder, 1);
  expect(byId['c_old_internet'].sortOrder, 2);
  expect(byId['c_cinema'].sortOrder, 0);

  // Nombres repetidos se distinguen con su antigua Subcategoría.
  expect(byId['c_internet'].name, 'Internet (Servicios)');
  expect(byId['c_old_internet'].name, 'Internet (Antiguos)');
  expect(byId['c_gas'].name, 'Gas');

  // Subcategoría archivada: su concepto queda archivado.
  expect(byId['c_old_internet'].isArchived, isTrue);
  expect(byId['c_internet'].isArchived, isFalse);

  // Presupuesto intacto.
  expect(byId['c_gas'].budgetCents, 5000);
}

void main() {
  group('Respaldo v4 → v5 (3 niveles)', () {
    test('sube los conceptos a la Categoría conservando IDs y movimientos', () {
      final parsed = BackupService.parseBackupJson(
        jsonEncode(<String, dynamic>{
          'app': BackupService.appIdentifier,
          'schemaVersion': 4,
          'exportedAt': '2026-12-10T12:00:00.000Z',
          'data': v4Data(),
        }),
      );
      expect(parsed.schemaVersion, 4);
      expect(parsed.migratedFromLegacySchema, isTrue);
      expect(parsed.snapshot.categories.map((c) => c.id), <String>[
        'cat_home',
        'cat_fun',
      ]);
      expectCollapsed(parsed.snapshot.concepts);
      expect(parsed.snapshot.transactions.single.conceptId, 'c_gas');

      // Exportar de nuevo produce un respaldo v5 sin subcategorías.
      final reencoded =
          jsonDecode(BackupService.encodeSnapshot(parsed.snapshot))
              as Map<String, dynamic>;
      expect(reencoded['schemaVersion'], 5);
      expect((reencoded['data'] as Map).containsKey('subcategories'), isFalse);
      final again = BackupService.parseBackupJson(jsonEncode(reencoded));
      expect(again.migratedFromLegacySchema, isFalse);
      expect(again.snapshot.concepts, parsed.snapshot.concepts);
    });

    test('rechaza un concepto v4 cuya subcategoría no existe', () {
      final data = v4Data();
      ((data['concepts'] as List).first as Map)['subcategoryId'] = 'sub_x';
      expect(
        () => BackupService.parseBackupJson(
          jsonEncode(<String, dynamic>{
            'app': BackupService.appIdentifier,
            'schemaVersion': 4,
            'data': data,
          }),
        ),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('Hive v4 → v5 (3 niveles)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('flujocaja_3niveles_');
      Hive.init(tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    Future<void> writeV4Boxes(String prefix) async {
      final data = v4Data();
      Future<void> fill(String box, String field) async {
        final b = await Hive.openBox<String>('$prefix$box');
        for (final m in (data[field] as List).cast<Map<String, dynamic>>()) {
          await b.put(m['id'] as String, jsonEncode(m));
        }
        await b.close();
      }

      final settings = await Hive.openBox<String>('${prefix}settings');
      await settings.put('app_settings', jsonEncode(data['settings']));
      await settings.put('schema_version', '4');
      await settings.close();
      await fill('accounts', 'accounts');
      await fill('macro_categories', 'macroCategories');
      await fill('categories', 'categories');
      await fill('subcategories', 'subcategories');
      await fill('concepts', 'concepts');
      await fill('transactions', 'transactions');
    }

    test(
      'migra la base, borra la caja de subcategorías y no se repite',
      () async {
        const prefix = 'v4_';
        await writeV4Boxes(prefix);

        var seeded = false;
        final repo = await HiveCashFlowRepository.open(
          boxPrefix: prefix,
          seedDataBuilder: () {
            seeded = true;
            throw StateError('no debe sembrar');
          },
        );
        final snap = await repo.loadSnapshot();
        expect(seeded, isFalse);
        expectCollapsed(snap.concepts);
        expect(snap.transactions.single.conceptId, 'c_gas');
        expect(snap.accounts.single.id, 'acc_1');
        await repo.close();

        expect(await Hive.boxExists('${prefix}subcategories'), isFalse);
        final settings = await Hive.openBox<String>('${prefix}settings');
        expect(settings.get('schema_version'), '5');
        await settings.close();

        // Reabrir no vuelve a migrar (los nombres no se duplican).
        final again = await HiveCashFlowRepository.open(boxPrefix: prefix);
        expectCollapsed((await again.loadSnapshot()).concepts);
        await again.close();
      },
    );

    test('termina un reemplazo pendiente guardado en formato v4', () async {
      const prefix = 'v4_pending_';
      await writeV4Boxes(prefix);
      final pending = await Hive.openBox<String>('${prefix}pending_replace');
      await pending.put(
        'pending_snapshot',
        jsonEncode(<String, dynamic>{
          'app': BackupService.appIdentifier,
          'schemaVersion': 4,
          'exportedAt': '2026-12-10T12:00:00.000Z',
          'data': v4Data(),
        }),
      );
      await pending.close();

      final repo = await HiveCashFlowRepository.open(boxPrefix: prefix);
      final snap = await repo.loadSnapshot();
      expectCollapsed(snap.concepts);
      await repo.close();
      expect(await Hive.boxExists('${prefix}subcategories'), isFalse);
    });
  });
}
