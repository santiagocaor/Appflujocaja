import '../models/account_model.dart';
import '../models/app_settings_model.dart';
import '../models/category_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';
import '../models/month_plan_model.dart';
import '../models/recurrence_exception_model.dart';
import '../models/recurring_rule_model.dart';
import '../models/subcategory_model.dart';
import '../models/transaction_model.dart';

/// Instantánea completa e inmutable del estado almacenado en el repositorio.
class CashFlowSnapshot {
  const CashFlowSnapshot({
    required this.settings,
    required this.accounts,
    required this.macroCategories,
    required this.categories,
    required this.subcategories,
    required this.concepts,
    required this.transactions,
    required this.recurringRules,
    required this.recurrenceExceptions,
    this.monthPlans = const <MonthPlanModel>[],
  });

  final AppSettingsModel settings;
  final List<AccountModel> accounts;
  final List<MacroCategoryModel> macroCategories;
  final List<CategoryModel> categories;
  final List<SubcategoryModel> subcategories;
  final List<ConceptModel> concepts;
  final List<TransactionModel> transactions;
  final List<RecurringRuleModel> recurringRules;
  final List<RecurrenceExceptionModel> recurrenceExceptions;

  /// Fotos del plan mensual (una por mes como máximo) para comparar plan vs real.
  final List<MonthPlanModel> monthPlans;

  CashFlowSnapshot copyWith({
    AppSettingsModel? settings,
    List<AccountModel>? accounts,
    List<MacroCategoryModel>? macroCategories,
    List<CategoryModel>? categories,
    List<SubcategoryModel>? subcategories,
    List<ConceptModel>? concepts,
    List<TransactionModel>? transactions,
    List<RecurringRuleModel>? recurringRules,
    List<RecurrenceExceptionModel>? recurrenceExceptions,
    List<MonthPlanModel>? monthPlans,
  }) {
    return CashFlowSnapshot(
      settings: settings ?? this.settings,
      accounts: accounts ?? this.accounts,
      macroCategories: macroCategories ?? this.macroCategories,
      categories: categories ?? this.categories,
      subcategories: subcategories ?? this.subcategories,
      concepts: concepts ?? this.concepts,
      transactions: transactions ?? this.transactions,
      recurringRules: recurringRules ?? this.recurringRules,
      recurrenceExceptions: recurrenceExceptions ?? this.recurrenceExceptions,
      monthPlans: monthPlans ?? this.monthPlans,
    );
  }
}

/// Contrato abstracto de persistencia.
///
/// Fase 1: [InMemoryCashFlowRepository].
/// Fase 2+: `HiveCashFlowRepository` (`hive_ce`).
/// Futuro: Supabase o Google Sheets sin modificar providers ni UI.
abstract class CashFlowRepository {
  Future<CashFlowSnapshot> loadSnapshot();

  Future<AppSettingsModel> getSettings();
  Future<void> saveSettings(AppSettingsModel settings);

  Future<List<AccountModel>> getAccounts();
  Future<void> saveAccount(AccountModel account);
  Future<void> deleteAccount(String id);

  Future<List<MacroCategoryModel>> getMacroCategories();
  Future<void> saveMacroCategory(MacroCategoryModel macroCategory);
  Future<void> deleteMacroCategory(String id);

  Future<List<CategoryModel>> getCategories();
  Future<void> saveCategory(CategoryModel category);
  Future<void> deleteCategory(String id);

  Future<List<SubcategoryModel>> getSubcategories();
  Future<void> saveSubcategory(SubcategoryModel subcategory);
  Future<void> deleteSubcategory(String id);

  Future<List<ConceptModel>> getConcepts();
  Future<void> saveConcept(ConceptModel concept);
  Future<void> deleteConcept(String id);

  Future<List<TransactionModel>> getTransactions();
  Future<void> saveTransaction(TransactionModel transaction);
  Future<void> deleteTransaction(String id);

  Future<List<RecurringRuleModel>> getRecurringRules();
  Future<void> saveRecurringRule(RecurringRuleModel rule);
  Future<void> deleteRecurringRule(String id);

  Future<List<RecurrenceExceptionModel>> getRecurrenceExceptions();
  Future<void> saveRecurrenceException(RecurrenceExceptionModel exception);
  Future<void> deleteRecurrenceException(String id);

  Future<List<MonthPlanModel>> getMonthPlans();

  /// Guarda (o reemplaza, por mes) la foto del plan mensual.
  Future<void> saveMonthPlan(MonthPlanModel plan);

  Future<void> replaceAll(CashFlowSnapshot snapshot);
}
