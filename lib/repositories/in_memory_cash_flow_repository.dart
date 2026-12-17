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
import 'cash_flow_repository.dart';

/// Implementación en memoria de [CashFlowRepository] para pruebas aisladas.
class InMemoryCashFlowRepository implements CashFlowRepository {
  InMemoryCashFlowRepository({required CashFlowSnapshot initialData})
    : _settings = initialData.settings,
      _accounts = <String, AccountModel>{
        for (final a in initialData.accounts) a.id: a,
      },
      _macroCategories = <String, MacroCategoryModel>{
        for (final m in initialData.macroCategories) m.id: m,
      },
      _categories = <String, CategoryModel>{
        for (final c in initialData.categories) c.id: c,
      },
      _subcategories = <String, SubcategoryModel>{
        for (final s in initialData.subcategories) s.id: s,
      },
      _concepts = <String, ConceptModel>{
        for (final c in initialData.concepts) c.id: c,
      },
      _transactions = <String, TransactionModel>{
        for (final t in initialData.transactions) t.id: t,
      },
      _recurringRules = <String, RecurringRuleModel>{
        for (final r in initialData.recurringRules) r.id: r,
      },
      _recurrenceExceptions = <String, RecurrenceExceptionModel>{
        for (final e in initialData.recurrenceExceptions) e.id: e,
      },
      _monthPlans = <String, MonthPlanModel>{
        for (final p in initialData.monthPlans) p.id: p,
      };

  AppSettingsModel _settings;
  final Map<String, AccountModel> _accounts;
  final Map<String, MacroCategoryModel> _macroCategories;
  final Map<String, CategoryModel> _categories;
  final Map<String, SubcategoryModel> _subcategories;
  final Map<String, ConceptModel> _concepts;
  final Map<String, TransactionModel> _transactions;
  final Map<String, RecurringRuleModel> _recurringRules;
  final Map<String, RecurrenceExceptionModel> _recurrenceExceptions;
  final Map<String, MonthPlanModel> _monthPlans;

  @override
  Future<CashFlowSnapshot> loadSnapshot() async {
    return CashFlowSnapshot(
      settings: _settings,
      accounts: List<AccountModel>.unmodifiable(_accounts.values),
      macroCategories: List<MacroCategoryModel>.unmodifiable(
        _macroCategories.values,
      ),
      categories: List<CategoryModel>.unmodifiable(_categories.values),
      subcategories: List<SubcategoryModel>.unmodifiable(_subcategories.values),
      concepts: List<ConceptModel>.unmodifiable(_concepts.values),
      transactions: List<TransactionModel>.unmodifiable(_transactions.values),
      recurringRules: List<RecurringRuleModel>.unmodifiable(
        _recurringRules.values,
      ),
      recurrenceExceptions: List<RecurrenceExceptionModel>.unmodifiable(
        _recurrenceExceptions.values,
      ),
      monthPlans: List<MonthPlanModel>.unmodifiable(_monthPlans.values),
    );
  }

  @override
  Future<AppSettingsModel> getSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettingsModel settings) async {
    _settings = settings;
  }

  @override
  Future<List<AccountModel>> getAccounts() async =>
      List<AccountModel>.unmodifiable(_accounts.values);

  @override
  Future<void> saveAccount(AccountModel account) async {
    _accounts[account.id] = account;
  }

  @override
  Future<void> deleteAccount(String id) async {
    _accounts.remove(id);
  }

  @override
  Future<List<MacroCategoryModel>> getMacroCategories() async =>
      List<MacroCategoryModel>.unmodifiable(_macroCategories.values);

  @override
  Future<void> saveMacroCategory(MacroCategoryModel macroCategory) async {
    _macroCategories[macroCategory.id] = macroCategory;
  }

  @override
  Future<void> deleteMacroCategory(String id) async {
    _macroCategories.remove(id);
  }

  @override
  Future<List<CategoryModel>> getCategories() async =>
      List<CategoryModel>.unmodifiable(_categories.values);

  @override
  Future<void> saveCategory(CategoryModel category) async {
    _categories[category.id] = category;
  }

  @override
  Future<void> deleteCategory(String id) async {
    _categories.remove(id);
  }

  @override
  Future<List<SubcategoryModel>> getSubcategories() async =>
      List<SubcategoryModel>.unmodifiable(_subcategories.values);

  @override
  Future<void> saveSubcategory(SubcategoryModel subcategory) async {
    _subcategories[subcategory.id] = subcategory;
  }

  @override
  Future<void> deleteSubcategory(String id) async {
    _subcategories.remove(id);
  }

  @override
  Future<List<ConceptModel>> getConcepts() async =>
      List<ConceptModel>.unmodifiable(_concepts.values);

  @override
  Future<void> saveConcept(ConceptModel concept) async {
    _concepts[concept.id] = concept;
  }

  @override
  Future<void> deleteConcept(String id) async {
    _concepts.remove(id);
  }

  @override
  Future<List<TransactionModel>> getTransactions() async =>
      List<TransactionModel>.unmodifiable(_transactions.values);

  @override
  Future<void> saveTransaction(TransactionModel transaction) async {
    _transactions[transaction.id] = transaction;
  }

  @override
  Future<void> deleteTransaction(String id) async {
    _transactions.remove(id);
  }

  @override
  Future<List<RecurringRuleModel>> getRecurringRules() async =>
      List<RecurringRuleModel>.unmodifiable(_recurringRules.values);

  @override
  Future<void> saveRecurringRule(RecurringRuleModel rule) async {
    _recurringRules[rule.id] = rule;
  }

  @override
  Future<void> deleteRecurringRule(String id) async {
    _recurringRules.remove(id);
  }

  @override
  Future<List<RecurrenceExceptionModel>> getRecurrenceExceptions() async =>
      List<RecurrenceExceptionModel>.unmodifiable(_recurrenceExceptions.values);

  @override
  Future<void> saveRecurrenceException(
    RecurrenceExceptionModel exception,
  ) async {
    _recurrenceExceptions[exception.id] = exception;
  }

  @override
  Future<void> deleteRecurrenceException(String id) async {
    _recurrenceExceptions.remove(id);
  }

  @override
  Future<void> replaceAll(CashFlowSnapshot snapshot) async {
    _settings = snapshot.settings;
    _accounts
      ..clear()
      ..addEntries(snapshot.accounts.map((a) => MapEntry(a.id, a)));
    _macroCategories
      ..clear()
      ..addEntries(snapshot.macroCategories.map((m) => MapEntry(m.id, m)));
    _categories
      ..clear()
      ..addEntries(snapshot.categories.map((c) => MapEntry(c.id, c)));
    _subcategories
      ..clear()
      ..addEntries(snapshot.subcategories.map((s) => MapEntry(s.id, s)));
    _concepts
      ..clear()
      ..addEntries(snapshot.concepts.map((c) => MapEntry(c.id, c)));
    _transactions
      ..clear()
      ..addEntries(snapshot.transactions.map((t) => MapEntry(t.id, t)));
    _recurringRules
      ..clear()
      ..addEntries(snapshot.recurringRules.map((r) => MapEntry(r.id, r)));
    _recurrenceExceptions
      ..clear()
      ..addEntries(snapshot.recurrenceExceptions.map((e) => MapEntry(e.id, e)));
    _monthPlans
      ..clear()
      ..addEntries(snapshot.monthPlans.map((p) => MapEntry(p.id, p)));
  }

  @override
  Future<List<MonthPlanModel>> getMonthPlans() async =>
      List<MonthPlanModel>.unmodifiable(_monthPlans.values);

  @override
  Future<void> saveMonthPlan(MonthPlanModel plan) async {
    _monthPlans[plan.id] = plan;
  }
}
