import 'package:flutter/material.dart';

import '../core/utils/money.dart';
import '../core/utils/week_calculator.dart';
import '../models/account_model.dart';
import '../models/app_settings_model.dart';
import '../models/category_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';
import '../models/recurrence_exception_model.dart';
import '../models/recurring_rule_model.dart';
import '../models/subcategory_model.dart';
import '../models/transaction_model.dart';
import '../repositories/cash_flow_repository.dart';
import 'recurrence_engine.dart';

/// Genera datos realistas de ejemplo en CAD para el arranque inicial.
///
/// Jerarquía de 4 niveles bajo Ingresos / Gastos:
/// Macro-categoría -> Categoría -> Subcategoría -> Concepto.
class MockSeedService {
  const MockSeedService._();

  // Cuentas
  static const String accBankId = 'acc_bank_main';
  static const String accCardId = 'acc_credit_card';
  static const String accCashId = 'acc_cash';

  // Nivel 1: Macro-categorías
  static const String macroIncomeWorkId = 'macro_income_work';
  static const String macroFixedExpensesId = 'macro_fixed_expenses';
  static const String macroVariableExpensesId = 'macro_variable_expenses';

  // Nivel 2: Categorías
  static const String catWorkId = 'cat_work';
  static const String catHousingId = 'cat_housing';
  static const String catLifestyleId = 'cat_lifestyle';
  static const String catFoodId = 'cat_food';
  static const String catTransportId = 'cat_transport';
  static const String catOtherExpensesId = 'cat_other_expenses';

  // Nivel 3: Subcategorías
  static const String subWorkId = 'sub_work';
  static const String subHousingId = 'sub_housing';
  static const String subLifestyleId = 'sub_lifestyle';
  static const String subFoodId = 'sub_food';
  static const String subTransportId = 'sub_transport';
  static const String subOtherExpensesId = 'sub_other_expenses';

  // Nivel 4: Conceptos (donde se registran movimientos y presupuestos)
  static const String conceptSalaryId = 'concept_salary';
  static const String conceptFreelanceId = 'concept_freelance';
  static const String conceptRentId = 'concept_rent';
  static const String conceptElectricityId = 'concept_electricity';
  static const String conceptGroceriesId = 'concept_groceries';
  static const String conceptTransportId = 'concept_transport';
  static const String conceptSubscriptionsId = 'concept_subscriptions';
  static const String conceptExtraExpenseId = 'concept_extra_expense';

  static CashFlowSnapshot createSeedData({DateTime? referenceToday}) {
    final today = WeekCalculator.dateOnly(referenceToday ?? DateTime.now());
    final currentWeekMonday = WeekCalculator.startOfWeek(today);

    // Arrancamos 4 semanas antes de la semana actual (normalizado al inicio del tramo).
    final startMonday = WeekCalculator.addDays(currentWeekMonday, -28);

    final settings = AppSettingsModel(
      startDate: startMonday,
      lowBalanceThresholdCents: 0,
    );

    final accounts = <AccountModel>[
      AccountModel(
        id: accBankId,
        name: 'Banco Principal',
        type: AccountType.bank,
        initialBalanceCents: Money.fromDollars(4200),
      ),
      AccountModel(
        id: accCardId,
        name: 'Tarjeta de Crédito',
        type: AccountType.creditCard,
        initialBalanceCents: Money.fromDollars(-950),
      ),
      AccountModel(
        id: accCashId,
        name: 'Efectivo',
        type: AccountType.cash,
        initialBalanceCents: Money.fromDollars(300),
      ),
    ];

    final macroCategories = <MacroCategoryModel>[
      MacroCategoryModel(
        id: macroIncomeWorkId,
        name: 'Ingresos Laborales',
        type: MacroCategoryType.income,
        colorValue: const Color(0xFF0D8A6A).toARGB32(),
        iconCodePoint: Icons.trending_up.codePoint,
        sortOrder: 0,
      ),
      MacroCategoryModel(
        id: macroFixedExpensesId,
        name: 'Gastos Fijos',
        type: MacroCategoryType.expense,
        colorValue: const Color(0xFF3949AB).toARGB32(),
        iconCodePoint: Icons.home_outlined.codePoint,
        sortOrder: 0,
      ),
      MacroCategoryModel(
        id: macroVariableExpensesId,
        name: 'Gastos Variables',
        type: MacroCategoryType.expense,
        colorValue: const Color(0xFFEF6C00).toARGB32(),
        iconCodePoint: Icons.shopping_cart_outlined.codePoint,
        sortOrder: 1,
      ),
    ];

    final categories = <CategoryModel>[
      CategoryModel(
        id: catWorkId,
        macroCategoryId: macroIncomeWorkId,
        name: 'Trabajo',
        iconCodePoint: Icons.work_outline.codePoint,
        sortOrder: 0,
      ),
      CategoryModel(
        id: catHousingId,
        macroCategoryId: macroFixedExpensesId,
        name: 'Vivienda',
        iconCodePoint: Icons.home_outlined.codePoint,
        sortOrder: 0,
      ),
      CategoryModel(
        id: catLifestyleId,
        macroCategoryId: macroFixedExpensesId,
        name: 'Estilo de vida',
        iconCodePoint: Icons.subscriptions_outlined.codePoint,
        sortOrder: 1,
      ),
      CategoryModel(
        id: catFoodId,
        macroCategoryId: macroVariableExpensesId,
        name: 'Alimentación',
        iconCodePoint: Icons.shopping_cart_outlined.codePoint,
        sortOrder: 0,
      ),
      CategoryModel(
        id: catTransportId,
        macroCategoryId: macroVariableExpensesId,
        name: 'Movilidad',
        iconCodePoint: Icons.directions_bus_outlined.codePoint,
        sortOrder: 1,
      ),
      CategoryModel(
        id: catOtherExpensesId,
        macroCategoryId: macroVariableExpensesId,
        name: 'Otros gastos',
        iconCodePoint: Icons.receipt_long_outlined.codePoint,
        sortOrder: 2,
      ),
    ];

    final subcategories = <SubcategoryModel>[
      SubcategoryModel(
        id: subWorkId,
        categoryId: catWorkId,
        name: 'Nómina y extras',
        iconCodePoint: Icons.attach_money.codePoint,
        sortOrder: 0,
      ),
      SubcategoryModel(
        id: subHousingId,
        categoryId: catHousingId,
        name: 'Arriendo y servicios',
        iconCodePoint: Icons.bolt_outlined.codePoint,
        sortOrder: 0,
      ),
      SubcategoryModel(
        id: subLifestyleId,
        categoryId: catLifestyleId,
        name: 'Servicios digitales',
        iconCodePoint: Icons.wifi.codePoint,
        sortOrder: 0,
      ),
      SubcategoryModel(
        id: subFoodId,
        categoryId: catFoodId,
        name: 'Mercado del hogar',
        iconCodePoint: Icons.shopping_cart_outlined.codePoint,
        sortOrder: 0,
      ),
      SubcategoryModel(
        id: subTransportId,
        categoryId: catTransportId,
        name: 'Transporte diario',
        iconCodePoint: Icons.directions_bus_outlined.codePoint,
        sortOrder: 0,
      ),
      SubcategoryModel(
        id: subOtherExpensesId,
        categoryId: catOtherExpensesId,
        name: 'Anuales e imprevistos',
        iconCodePoint: Icons.receipt_long_outlined.codePoint,
        sortOrder: 0,
      ),
    ];

    final concepts = <ConceptModel>[
      const ConceptModel(
        id: conceptSalaryId,
        subcategoryId: subWorkId,
        name: 'Salario',
        sortOrder: 0,
      ),
      const ConceptModel(
        id: conceptFreelanceId,
        subcategoryId: subWorkId,
        name: 'Ingresos extra',
        sortOrder: 1,
      ),
      ConceptModel(
        id: conceptRentId,
        subcategoryId: subHousingId,
        name: 'Alquiler',
        budgetCents: Money.fromDollars(1900),
        budgetPeriod: BudgetPeriod.monthly,
        sortOrder: 0,
      ),
      ConceptModel(
        id: conceptElectricityId,
        subcategoryId: subHousingId,
        name: 'Electricidad',
        budgetCents: Money.fromDollars(160),
        budgetPeriod: BudgetPeriod.monthly,
        sortOrder: 1,
      ),
      ConceptModel(
        id: conceptSubscriptionsId,
        subcategoryId: subLifestyleId,
        name: 'Suscripciones',
        budgetCents: Money.fromDollars(100),
        budgetPeriod: BudgetPeriod.monthly,
        sortOrder: 0,
      ),
      ConceptModel(
        id: conceptGroceriesId,
        subcategoryId: subFoodId,
        name: 'Supermercado',
        budgetCents: Money.fromDollars(230),
        budgetPeriod: BudgetPeriod.weekly,
        sortOrder: 0,
      ),
      ConceptModel(
        id: conceptTransportId,
        subcategoryId: subTransportId,
        name: 'Transporte',
        budgetCents: Money.fromDollars(80),
        budgetPeriod: BudgetPeriod.weekly,
        sortOrder: 0,
      ),
      const ConceptModel(
        id: conceptExtraExpenseId,
        subcategoryId: subOtherExpensesId,
        name: 'Imprevistos / Anuales',
        sortOrder: 0,
      ),
    ];

    final firstFriday = WeekCalculator.addDays(startMonday, 4);
    final firstSaturday = WeekCalculator.addDays(startMonday, 5);

    final recurringRules = <RecurringRuleModel>[
      RecurringRuleModel(
        id: 'rule_salary',
        type: TransactionType.income,
        startDate: firstFriday,
        frequency: RecurrenceFrequency.biweekly,
        amountCents: Money.fromDollars(2200),
        description: 'Salario quincenal',
        accountId: accBankId,
        conceptId: conceptSalaryId,
      ),
      RecurringRuleModel(
        id: 'rule_rent',
        type: TransactionType.expense,
        startDate: startMonday,
        frequency: RecurrenceFrequency.monthly,
        dayOfMonth: 1,
        amountCents: Money.fromDollars(1850),
        description: 'Canon de arrendamiento',
        accountId: accBankId,
        conceptId: conceptRentId,
      ),
      RecurringRuleModel(
        id: 'rule_electricity',
        type: TransactionType.expense,
        startDate: startMonday,
        frequency: RecurrenceFrequency.monthly,
        dayOfMonth: 15,
        amountCents: Money.fromDollars(140),
        description: 'Factura de electricidad',
        accountId: accBankId,
        conceptId: conceptElectricityId,
      ),
      RecurringRuleModel(
        id: 'rule_groceries',
        type: TransactionType.expense,
        startDate: firstSaturday,
        frequency: RecurrenceFrequency.weekly,
        amountCents: Money.fromDollars(210),
        description: 'Mercado semanal',
        accountId: accCardId,
        conceptId: conceptGroceriesId,
      ),
      RecurringRuleModel(
        id: 'rule_transport',
        type: TransactionType.expense,
        startDate: startMonday,
        frequency: RecurrenceFrequency.weekly,
        amountCents: Money.fromDollars(65),
        description: 'Recarga transporte y movilidad',
        accountId: accCashId,
        conceptId: conceptTransportId,
      ),
      RecurringRuleModel(
        id: 'rule_subscriptions',
        type: TransactionType.expense,
        startDate: startMonday,
        frequency: RecurrenceFrequency.monthly,
        dayOfMonth: 10,
        amountCents: Money.fromDollars(85),
        description: 'Streaming, nube y apps',
        accountId: accCardId,
        conceptId: conceptSubscriptionsId,
      ),
      RecurringRuleModel(
        id: 'rule_card_payment',
        type: TransactionType.transfer,
        startDate: startMonday,
        frequency: RecurrenceFrequency.monthly,
        dayOfMonth: 20,
        amountCents: Money.fromDollars(800),
        description: 'Pago mensual Tarjeta de Crédito',
        accountId: accBankId,
        destinationAccountId: accCardId,
      ),
    ];

    const engine = RecurrenceEngine();
    final yesterday = WeekCalculator.addDays(today, -1);
    final pastInstances = engine.generateInstances(
      rules: recurringRules,
      exceptions: const <RecurrenceExceptionModel>[],
      rangeStart: startMonday,
      rangeEnd: yesterday,
    );

    final exceptions = <RecurrenceExceptionModel>[];
    for (final inst in pastInstances) {
      exceptions.add(
        RecurrenceExceptionModel(
          id: 'exc_actual_${inst.recurringRuleId}_${WeekCalculator.toIsoDate(inst.originalOccurrenceDate!)}',
          ruleId: inst.recurringRuleId!,
          originalDate: inst.originalOccurrenceDate!,
          exceptionType: RecurrenceExceptionType.modified,
          overrideStatus: TransactionStatus.actual,
        ),
      );
    }

    final twoWeeksAgoWed = WeekCalculator.addDays(currentWeekMonday, -12);
    final lastWeekTue = WeekCalculator.addDays(currentWeekMonday, -6);
    final nextWeekWed = WeekCalculator.addDays(currentWeekMonday, 9);

    final standaloneTransactions = <TransactionModel>[
      TransactionModel(
        id: 'tx_seed_freelance',
        type: TransactionType.income,
        date: twoWeeksAgoWed,
        amountCents: Money.fromDollars(450),
        description: 'Asesoría puntual freelance',
        status: TransactionStatus.actual,
        accountId: accBankId,
        conceptId: conceptFreelanceId,
      ),
      TransactionModel(
        id: 'tx_seed_atm',
        type: TransactionType.transfer,
        date: lastWeekTue,
        amountCents: Money.fromDollars(150),
        description: 'Retiro cajero automático',
        status: TransactionStatus.actual,
        accountId: accBankId,
        destinationAccountId: accCashId,
      ),
      TransactionModel(
        id: 'tx_seed_annual_alert',
        type: TransactionType.expense,
        date: nextWeekWed,
        amountCents: Money.fromDollars(9500),
        description: 'Seguro anual e impuestos',
        status: TransactionStatus.projected,
        accountId: accBankId,
        conceptId: conceptExtraExpenseId,
      ),
    ];

    return CashFlowSnapshot(
      settings: settings,
      accounts: accounts,
      macroCategories: macroCategories,
      categories: categories,
      subcategories: subcategories,
      concepts: concepts,
      transactions: standaloneTransactions,
      recurringRules: recurringRules,
      recurrenceExceptions: exceptions,
    );
  }
}
