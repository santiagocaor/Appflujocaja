import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:app_flujocaja/ui/widgets/quick_transaction_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Regresión: al editar "esta y las siguientes" desde una ocurrencia ya
/// Realizada, el formulario debe proponer el estado por defecto de la serie
/// (Proyectado), no el de la ocurrencia; si no, todas las futuras nacerían
/// Realizadas.
void main() {
  const ruleId = 'rule_form_status';
  final today = DateTime(2026, 12, 14);
  final occurrence = DateTime(2026, 12, 21);

  setUpAll(() async {
    await initializeDateFormatting('es_CO', null);
  });

  late ProviderContainer container;
  late RecurringRuleModel rule;
  late TransactionModel realizedInstance;

  Future<void> setUpData() async {
    final seed = MockSeedService.createSeedData(referenceToday: today);
    rule = RecurringRuleModel(
      id: ruleId,
      type: TransactionType.expense,
      startDate: DateTime(2026, 12, 7),
      frequency: RecurrenceFrequency.weekly,
      amountCents: 5000,
      description: 'Serie semanal',
      accountId: seed.accounts.first.id,
      conceptId: seed.concepts.first.id,
    );
    container = ProviderContainer(
      overrides: <Override>[
        todayProvider.overrideWithValue(today),
        cashFlowRepositoryProvider.overrideWithValue(
          InMemoryCashFlowRepository(initialData: seed),
        ),
      ],
    );
    await container.read(cashFlowDataProvider.future);
    final notifier = container.read(cashFlowDataProvider.notifier);
    await notifier.addRecurringRule(rule);

    final instance = container
        .read(recurrenceEngineProvider)
        .generateInstances(
          rules: <RecurringRuleModel>[rule],
          exceptions: const <RecurrenceExceptionModel>[],
          rangeStart: occurrence,
          rangeEnd: occurrence,
        )
        .single;
    await notifier.toggleTransactionStatus(instance);
    realizedInstance = instance.copyWith(status: TransactionStatus.actual);
  }

  Future<void> pumpForm(WidgetTester tester, TransactionEditKind kind) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final viewModel = container.read(matrixViewModelProvider).requireValue;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showQuickTransactionForm(
                    context: context,
                    viewModel: viewModel,
                    editRequest: TransactionEditRequest(
                      kind: kind,
                      transaction: realizedInstance,
                      recurringRule: rule,
                    ),
                  ),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Set<TransactionStatus> selectedStatus(WidgetTester tester) => tester
      .widget<SegmentedButton<TransactionStatus>>(
        find.byType(SegmentedButton<TransactionStatus>),
      )
      .selected;

  testWidgets('"esta y las siguientes" desde una ocurrencia Realizada propone '
      'Proyectado y, al guardar, solo esa ocurrencia sigue Realizada', (
    tester,
  ) async {
    await tester.runAsync(setUpData);
    addTearDown(container.dispose);
    expect(realizedInstance.status, TransactionStatus.actual);

    await pumpForm(tester, TransactionEditKind.thisAndFollowing);
    expect(find.text('Editar esta y las siguientes'), findsOneWidget);
    expect(selectedStatus(tester), <TransactionStatus>{
      TransactionStatus.projected,
    });

    final save = find.text('Guardar cambios');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Editar esta y las siguientes'), findsNothing);

    final snapshot = container.read(cashFlowDataProvider).requireValue;
    final newRule = snapshot.recurringRules.singleWhere(
      (r) =>
          r.id != ruleId &&
          r.description == 'Serie semanal' &&
          r.startDate == occurrence,
    );
    expect(newRule.defaultStatus, TransactionStatus.projected);

    final statuses = container
        .read(recurrenceEngineProvider)
        .generateInstances(
          rules: <RecurringRuleModel>[newRule],
          exceptions: snapshot.recurrenceExceptions,
          rangeStart: occurrence,
          rangeEnd: DateTime(2027, 1, 11),
        )
        .map((t) => t.status)
        .toList();
    expect(statuses, <TransactionStatus>[
      TransactionStatus.actual, // 21 Dic: conserva su marca
      TransactionStatus.projected, // 28 Dic
      TransactionStatus.projected, // 4 Ene
      TransactionStatus.projected, // 11 Ene
    ]);
  });

  testWidgets('"solo esta" sigue proponiendo el estado de la ocurrencia', (
    tester,
  ) async {
    await tester.runAsync(setUpData);
    addTearDown(container.dispose);

    await pumpForm(tester, TransactionEditKind.singleOccurrence);
    expect(find.text('Editar esta ocurrencia'), findsOneWidget);
    expect(selectedStatus(tester), <TransactionStatus>{
      TransactionStatus.actual,
    });
  });
}
