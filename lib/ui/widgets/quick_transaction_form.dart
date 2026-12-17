import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/category_icons.dart';
import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../models/account_model.dart';
import '../../models/category_model.dart';
import '../../models/concept_model.dart';
import '../../models/macro_category_model.dart';
import '../../models/recurrence_exception_model.dart';
import '../../models/recurring_rule_model.dart';
import '../../models/subcategory_model.dart';
import '../../models/transaction_model.dart';
import '../../providers/cashflow_providers.dart';
import '../../services/recurrence_engine.dart';

enum _FormMode { conceptMovement, transfer }

enum _RecurrenceEndMode { never, onDate, afterCount }

/// Define el modo de edición cuando [QuickTransactionForm] no crea un registro nuevo.
enum TransactionEditKind {
  standalone,
  singleOccurrence,
  thisAndFollowing,
}

class TransactionEditRequest {
  const TransactionEditRequest({
    required this.kind,
    required this.transaction,
    this.recurringRule,
  });

  final TransactionEditKind kind;
  final TransactionModel transaction;
  final RecurringRuleModel? recurringRule;
}

typedef _ConceptOption = ({
  ConceptModel concept,
  SubcategoryModel subcategory,
  CategoryModel category,
  MacroCategoryModel macroCategory,
});

/// Abre el formulario de registro o edición en BottomSheet (móvil) o Dialog (web/escritorio).
Future<bool?> showQuickTransactionForm({
  required BuildContext context,
  required MatrixViewModel viewModel,
  DateTime? initialDate,
  String? initialConceptId,
  bool initialTransferMode = false,
  TransactionEditRequest? editRequest,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 720;
  final formWidget = QuickTransactionForm(
    viewModel: viewModel,
    initialDate: initialDate,
    initialConceptId: initialConceptId,
    initialTransferMode: initialTransferMode,
    editRequest: editRequest,
  );

  if (isWide) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540, maxHeight: 740),
          child: formWidget,
        ),
      ),
    );
  }

  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.92,
        ),
        child: formWidget,
      ),
    ),
  );
}

/// Día del mes de una regla mensual que empieza en [startDate].
///
/// Al editar "esta y las siguientes" de una serie mensual ([previousRule]),
/// conserva su día objetivo si [startDate] es la ocurrencia recortada al fin
/// de mes de ese día. Ej.: una serie del día 31 genera el 28 Feb; editarla
/// desde ahí debe seguir en el 31 (o el último día de cada mes) y no quedar
/// fijada en el 28 para siempre. Si el usuario elige otro día, se usa ese.
int monthlyDayOfMonthForRule({
  required DateTime startDate,
  RecurringRuleModel? previousRule,
}) {
  if (previousRule == null ||
      previousRule.frequency != RecurrenceFrequency.monthly) {
    return startDate.day;
  }
  final targetDay = previousRule.dayOfMonth ?? previousRule.startDate.day;
  final lastDay = WeekCalculator.daysInMonth(startDate.year, startDate.month);
  final clampedTarget = targetDay > lastDay ? lastDay : targetDay;
  return clampedTarget == startDate.day ? targetDay : startDate.day;
}

class QuickTransactionForm extends ConsumerStatefulWidget {
  const QuickTransactionForm({
    super.key,
    required this.viewModel,
    this.initialDate,
    this.initialConceptId,
    this.initialTransferMode = false,
    this.editRequest,
  });

  final MatrixViewModel viewModel;
  final DateTime? initialDate;
  final String? initialConceptId;
  final bool initialTransferMode;
  final TransactionEditRequest? editRequest;

  @override
  ConsumerState<QuickTransactionForm> createState() =>
      _QuickTransactionFormState();
}

class _QuickTransactionFormState extends ConsumerState<QuickTransactionForm> {
  static const _uuid = Uuid();

  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _amountController = TextEditingController();
  final _intervalDaysController = TextEditingController(text: '10');
  final _maxOccurrencesController = TextEditingController(text: '6');
  final _semiMonthlyDay1Controller = TextEditingController(text: '1');
  final _semiMonthlyDay2Controller = TextEditingController(text: '15');

  late _FormMode _mode;
  late DateTime _selectedDate;
  String? _selectedConceptId;
  String? _selectedAccountId;
  String? _selectedDestinationAccountId;
  TransactionStatus _status = TransactionStatus.projected;
  bool _statusTouchedByUser = false;
  RecurrenceFrequency _frequency = RecurrenceFrequency.once;
  _RecurrenceEndMode _endMode = _RecurrenceEndMode.never;
  DateTime? _endDate;
  bool _saving = false;

  late final List<_ConceptOption> _conceptOptions;
  late final List<AccountModel> _availableAccounts;

  TransactionEditRequest? get _edit => widget.editRequest;
  bool get _isEditing => _edit != null;
  bool get _isSingleOccurrenceEdit =>
      _edit?.kind == TransactionEditKind.singleOccurrence;
  bool get _isThisAndFollowingEdit =>
      _edit?.kind == TransactionEditKind.thisAndFollowing;
  bool get _showRecurrenceControls => !_isSingleOccurrenceEdit;

  @override
  void initState() {
    super.initState();

    final editingConceptId = widget.editRequest?.transaction.conceptId;
    _conceptOptions = <_ConceptOption>[
      for (final macroGroup in widget.viewModel.incomeGroups)
        for (final catGroup in macroGroup.categories)
          for (final subGroup in catGroup.subcategories)
            for (final concept in subGroup.concepts)
              if ((!macroGroup.macroCategory.isArchived &&
                      !catGroup.category.isArchived &&
                      !subGroup.subcategory.isArchived &&
                      !concept.isArchived) ||
                  concept.id == editingConceptId)
                (
                  concept: concept,
                  subcategory: subGroup.subcategory,
                  category: catGroup.category,
                  macroCategory: macroGroup.macroCategory,
                ),
      for (final macroGroup in widget.viewModel.expenseGroups)
        for (final catGroup in macroGroup.categories)
          for (final subGroup in catGroup.subcategories)
            for (final concept in subGroup.concepts)
              if ((!macroGroup.macroCategory.isArchived &&
                      !catGroup.category.isArchived &&
                      !subGroup.subcategory.isArchived &&
                      !concept.isArchived) ||
                  concept.id == editingConceptId)
                (
                  concept: concept,
                  subcategory: subGroup.subcategory,
                  category: catGroup.category,
                  macroCategory: macroGroup.macroCategory,
                ),
    ];

    final startDate = widget.viewModel.settings.startDate;
    final edit = widget.editRequest;

    // Construir lista de cuentas disponibles incluyendo las cuentas históricas
    // (aunque estén archivadas) si estamos editando un movimiento que las referencia.
    final accountList = List<AccountModel>.from(widget.viewModel.accounts);
    if (edit != null) {
      for (final refId in <String?>[
        edit.transaction.accountId,
        edit.transaction.destinationAccountId,
      ]) {
        if (refId != null && !accountList.any((a) => a.id == refId)) {
          final historical = widget.viewModel.accountsById[refId];
          if (historical != null) {
            accountList.add(historical);
          }
        }
      }
    }
    _availableAccounts = List<AccountModel>.unmodifiable(accountList);

    if (edit != null) {
      final tx = edit.transaction;
      _mode = tx.type == TransactionType.transfer
          ? _FormMode.transfer
          : _FormMode.conceptMovement;
      _selectedDate = WeekCalculator.compareDates(tx.date, startDate) < 0
          ? startDate
          : tx.date;
      _amountController.text = Money.formatForInput(tx.amountCents);
      _descriptionController.text = tx.description;
      _selectedAccountId =
          _availableAccounts.any((a) => a.id == tx.accountId)
          ? tx.accountId
          : (_availableAccounts.isNotEmpty
                ? _availableAccounts.first.id
                : null);
      if (tx.destinationAccountId != null &&
          _availableAccounts.any((a) => a.id == tx.destinationAccountId)) {
        _selectedDestinationAccountId = tx.destinationAccountId;
      } else {
        final otherAccounts = _availableAccounts
            .where((a) => a.id != _selectedAccountId)
            .toList();
        _selectedDestinationAccountId = otherAccounts.isNotEmpty
            ? otherAccounts.first.id
            : null;
      }
      _status = tx.status;

      // Si editamos una sola ocurrencia recurrente, filtrar/mantener mismo tipo si aplica
      if (tx.conceptId != null &&
          _conceptOptions.any((o) => o.concept.id == tx.conceptId)) {
        _selectedConceptId = tx.conceptId;
      } else {
        _selectedConceptId = _conceptOptions.isNotEmpty
            ? _conceptOptions.first.concept.id
            : null;
      }

      if (edit.kind == TransactionEditKind.thisAndFollowing &&
          edit.recurringRule != null) {
        final rule = edit.recurringRule!;
        // El estado elegido aquí es el estado por defecto de toda la serie
        // nueva: partir del de la serie, no del de la ocurrencia elegida (si
        // esa ya estaba Realizada, todas las futuras nacerían Realizadas). El
        // estado propio de esta ocurrencia lo conserva el provider.
        _status = rule.defaultStatus;
        _frequency = rule.frequency == RecurrenceFrequency.once
            ? RecurrenceFrequency.monthly
            : rule.frequency;
        if (rule.intervalDays != null) {
          _intervalDaysController.text = rule.intervalDays.toString();
        }
        if (rule.frequency == RecurrenceFrequency.semiMonthly) {
          _semiMonthlyDay1Controller.text = (rule.dayOfMonth ?? 1).toString();
          _semiMonthlyDay2Controller.text = (rule.secondDayOfMonth ?? 15)
              .toString();
        }
        if (rule.endDate != null) {
          _endMode = _RecurrenceEndMode.onDate;
          _endDate = rule.endDate;
        } else if (rule.maxOccurrences != null) {
          _endMode = _RecurrenceEndMode.afterCount;
          final occDate = tx.originalOccurrenceDate ?? tx.date;
          final beforeOcc = WeekCalculator.addDays(occDate, -1);
          final priorCount =
              WeekCalculator.compareDates(beforeOcc, rule.startDate) >= 0
              ? const RecurrenceEngine()
                    .generateInstances(
                      rules: <RecurringRuleModel>[rule],
                      exceptions: const <RecurrenceExceptionModel>[],
                      rangeStart: rule.startDate,
                      rangeEnd: beforeOcc,
                    )
                    .length
              : 0;
          final remaining = math.max(1, rule.maxOccurrences! - priorCount);
          _maxOccurrencesController.text = remaining.toString();
        } else {
          _endMode = _RecurrenceEndMode.never;
        }
      }
      return;
    }

    _mode = widget.initialTransferMode
        ? _FormMode.transfer
        : _FormMode.conceptMovement;

    final proposedDate = WeekCalculator.dateOnly(
      widget.initialDate ?? widget.viewModel.today,
    );
    _selectedDate = WeekCalculator.compareDates(proposedDate, startDate) < 0
        ? startDate
        : proposedDate;

    _selectedConceptId =
        (widget.initialConceptId != null &&
            _conceptOptions.any((o) => o.concept.id == widget.initialConceptId))
        ? widget.initialConceptId
        : (_conceptOptions.isNotEmpty ? _conceptOptions.first.concept.id : null);

    _selectedAccountId = _availableAccounts.isNotEmpty
        ? _availableAccounts.first.id
        : null;
    _selectedDestinationAccountId = _availableAccounts.length > 1
        ? _availableAccounts[1].id
        : null;

    _status =
        WeekCalculator.compareDates(_selectedDate, widget.viewModel.today) <= 0
        ? TransactionStatus.actual
        : TransactionStatus.projected;

    if (_selectedDate.day >= 15) {
      _semiMonthlyDay1Controller.text = '15';
      _semiMonthlyDay2Controller.text = '30';
    } else {
      _semiMonthlyDay1Controller.text = '1';
      _semiMonthlyDay2Controller.text = '15';
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _amountController.dispose();
    _intervalDaysController.dispose();
    _maxOccurrencesController.dispose();
    _semiMonthlyDay1Controller.dispose();
    _semiMonthlyDay2Controller.dispose();
    super.dispose();
  }

  List<_ConceptOption> get _availableConceptOptions {
    if (_isSingleOccurrenceEdit) {
      // Una excepción de recurrencia no cambia el tipo (income vs expense) de la regla.
      final targetType = _edit!.transaction.type == TransactionType.income
          ? MacroCategoryType.income
          : MacroCategoryType.expense;
      return _conceptOptions
          .where((o) => o.macroCategory.type == targetType)
          .toList();
    }
    return _conceptOptions;
  }

  _ConceptOption? get _currentConceptOption {
    if (_selectedConceptId == null) return null;
    for (final opt in _availableConceptOptions) {
      if (opt.concept.id == _selectedConceptId) return opt;
    }
    return null;
  }

  Future<void> _pickDate() async {
    final startDate = widget.viewModel.settings.startDate;
    final lastYear = math.max(
      math.max(startDate.year + 10, _selectedDate.year + 5),
      widget.viewModel.today.year + 10,
    );
    final lastDate = DateTime(lastYear, 12, 31);
    final safeInitial =
        WeekCalculator.compareDates(_selectedDate, startDate) < 0
        ? startDate
        : (WeekCalculator.compareDates(_selectedDate, lastDate) > 0
              ? lastDate
              : _selectedDate);

    final picked = await showDatePicker(
      context: context,
      locale: const Locale('es', 'CO'),
      initialDate: safeInitial,
      firstDate: startDate,
      lastDate: lastDate,
    );
    if (picked != null) {
      setState(() {
        _selectedDate = WeekCalculator.dateOnly(picked);
        if (_endDate != null &&
            WeekCalculator.compareDates(_endDate!, _selectedDate) < 0) {
          _endDate = _selectedDate;
        }
        if (!_isEditing && !_statusTouchedByUser) {
          _status =
              (_frequency != RecurrenceFrequency.once ||
                  WeekCalculator.compareDates(
                        _selectedDate,
                        widget.viewModel.today,
                      ) >
                      0)
              ? TransactionStatus.projected
              : TransactionStatus.actual;
        }
      });
    }
  }

  Future<void> _pickEndDate() async {
    final endLastYear = math.max(
      _selectedDate.year + 10,
      (_endDate?.year ?? _selectedDate.year) + 5,
    );
    final endLastDate = DateTime(endLastYear, 12, 31);
    final proposed = _endDate ?? WeekCalculator.addDays(_selectedDate, 30);
    final safeInitial = WeekCalculator.compareDates(proposed, _selectedDate) < 0
        ? _selectedDate
        : (WeekCalculator.compareDates(proposed, endLastDate) > 0
              ? endLastDate
              : proposed);

    final picked = await showDatePicker(
      context: context,
      locale: const Locale('es', 'CO'),
      initialDate: safeInitial,
      firstDate: _selectedDate,
      lastDate: endLastDate,
    );
    if (picked != null) {
      setState(() {
        _endDate = WeekCalculator.dateOnly(picked);
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final startDate = widget.viewModel.settings.startDate;
    if (WeekCalculator.compareDates(_selectedDate, startDate) < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'La fecha no puede ser anterior a ${WeekCalculator.formatShortDate(startDate)}.',
          ),
        ),
      );
      return;
    }

    final amountCents = Money.tryParseToCents(_amountController.text);
    if (amountCents == null || amountCents <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingresa un monto válido mayor a 0.')),
      );
      return;
    }

    if (_selectedAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Crea o selecciona al menos una cuenta en Configuración antes de registrar movimientos.',
          ),
        ),
      );
      return;
    }

    if (_mode == _FormMode.transfer) {
      if (_selectedDestinationAccountId == null ||
          _selectedDestinationAccountId == _selectedAccountId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'En una transferencia, la cuenta destino debe ser distinta de la cuenta origen.',
            ),
          ),
        );
        return;
      }
    } else if (_currentConceptOption == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona un concepto.')),
      );
      return;
    }

    final TransactionType resolvedType;
    if (_selectedAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Crea o selecciona al menos una cuenta en Configuración antes de registrar movimientos.',
          ),
        ),
      );
      return;
    }

    if (_mode == _FormMode.transfer) {
      resolvedType = TransactionType.transfer;
    } else {
      resolvedType =
          _currentConceptOption!.macroCategory.type == MacroCategoryType.income
          ? TransactionType.income
          : TransactionType.expense;
    }

    final description = _descriptionController.text.trim().isEmpty
        ? (_mode == _FormMode.transfer
              ? 'Transferencia entre cuentas'
              : _currentConceptOption!.concept.name)
        : _descriptionController.text.trim();

    setState(() => _saving = true);

    try {
      final notifier = ref.read(cashFlowDataProvider.notifier);
      final edit = _edit;

      if (edit != null) {
        switch (edit.kind) {
          case TransactionEditKind.standalone:
            if (_frequency == RecurrenceFrequency.once) {
              final updated = TransactionModel(
                id: edit.transaction.id,
                type: resolvedType,
                date: _selectedDate,
                amountCents: amountCents,
                description: description,
                status: _status,
                accountId: _selectedAccountId!,
                destinationAccountId: _mode == _FormMode.transfer
                    ? _selectedDestinationAccountId
                    : null,
                conceptId: _mode == _FormMode.transfer
                    ? null
                    : _selectedConceptId,
              );
              await notifier.updateTransaction(updated);
            } else {
              final rule = _buildRuleOrShowError(
                id: _uuid.v4(),
                resolvedType: resolvedType,
                amountCents: amountCents,
                description: description,
              );
              if (rule == null) return;
              await notifier.convertTransactionToRecurringRule(
                transactionId: edit.transaction.id,
                rule: rule,
              );
            }

          case TransactionEditKind.singleOccurrence:
            await notifier.editSingleOccurrence(
              originalInstance: edit.transaction,
              newDate: _selectedDate,
              newAmountCents: amountCents,
              newDescription: description,
              newStatus: _status,
              newAccountId: _selectedAccountId!,
              newDestinationAccountId: _mode == _FormMode.transfer
                  ? _selectedDestinationAccountId
                  : null,
              newConceptId: _mode == _FormMode.transfer
                  ? null
                  : _selectedConceptId,
            );

          case TransactionEditKind.thisAndFollowing:
            final rule = _buildRuleOrShowError(
              id: _uuid.v4(),
              resolvedType: resolvedType,
              amountCents: amountCents,
              description: description,
            );
            if (rule == null) return;
            await notifier.editRecurringThisAndFollowing(
              originalRule: edit.recurringRule!,
              occurrenceOriginalDate:
                  edit.transaction.originalOccurrenceDate ??
                  edit.transaction.date,
              newRule: rule,
            );
        }

        if (mounted) {
          Navigator.of(context).pop(true);
        }
        return;
      }

      // Modo creación
      if (_frequency == RecurrenceFrequency.once) {
        final tx = TransactionModel(
          id: _uuid.v4(),
          type: resolvedType,
          date: _selectedDate,
          amountCents: amountCents,
          description: description,
          status: _status,
          accountId: _selectedAccountId!,
          destinationAccountId: _mode == _FormMode.transfer
              ? _selectedDestinationAccountId
              : null,
          conceptId: _mode == _FormMode.transfer ? null : _selectedConceptId,
        );
        await notifier.addTransaction(tx);
      } else {
        final rule = _buildRuleOrShowError(
          id: _uuid.v4(),
          resolvedType: resolvedType,
          amountCents: amountCents,
          description: description,
        );
        if (rule == null) return;
        await notifier.addRecurringRule(rule);
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  RecurringRuleModel? _buildRuleOrShowError({
    required String id,
    required TransactionType resolvedType,
    required int amountCents,
    required String description,
  }) {
    int? intervalDays;
    if (_frequency == RecurrenceFrequency.everyXDays) {
      intervalDays = int.tryParse(_intervalDaysController.text.trim());
      if (intervalDays == null || intervalDays <= 0) {
        setState(() => _saving = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Indica un intervalo de días válido (> 0).'),
            ),
          );
        }
        return null;
      }
    }

    DateTime? endDate;
    int? maxOccurrences;
    if (_endMode == _RecurrenceEndMode.onDate) {
      if (_endDate == null) {
        setState(() => _saving = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Selecciona una fecha de fin para la serie.'),
            ),
          );
        }
        return null;
      }
      if (WeekCalculator.compareDates(_endDate!, _selectedDate) < 0) {
        setState(() => _saving = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'La fecha de fin no puede ser anterior a la fecha de inicio.',
              ),
            ),
          );
        }
        return null;
      }
      endDate = _endDate;
    } else if (_endMode == _RecurrenceEndMode.afterCount) {
      maxOccurrences = int.tryParse(_maxOccurrencesController.text.trim());
      if (maxOccurrences == null || maxOccurrences <= 0) {
        setState(() => _saving = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Indica un número válido de repeticiones (> 0).'),
            ),
          );
        }
        return null;
      }
    }

    int? dayOfMonth;
    int? secondDayOfMonth;
    if (_frequency == RecurrenceFrequency.monthly) {
      dayOfMonth = monthlyDayOfMonthForRule(
        startDate: _selectedDate,
        previousRule: _isThisAndFollowingEdit ? _edit!.recurringRule : null,
      );
    } else if (_frequency == RecurrenceFrequency.semiMonthly) {
      final d1 = int.tryParse(_semiMonthlyDay1Controller.text.trim());
      final d2 = int.tryParse(_semiMonthlyDay2Controller.text.trim());
      if (d1 == null || d1 < 1 || d1 > 31 || d2 == null || d2 < 1 || d2 > 31) {
        setState(() => _saving = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Indica dos días del mes válidos (entre 1 y 31).'),
            ),
          );
        }
        return null;
      }
      dayOfMonth = d1;
      secondDayOfMonth = d2;
    }

    return RecurringRuleModel(
      id: id,
      type: resolvedType,
      startDate: _selectedDate,
      endDate: endDate,
      maxOccurrences: maxOccurrences,
      frequency: _frequency,
      intervalDays: intervalDays,
      dayOfMonth: dayOfMonth,
      secondDayOfMonth: secondDayOfMonth,
      amountCents: amountCents,
      description: description,
      accountId: _selectedAccountId!,
      destinationAccountId: _mode == _FormMode.transfer
          ? _selectedDestinationAccountId
          : null,
      conceptId: _mode == _FormMode.transfer ? null : _selectedConceptId,
      defaultStatus: _status,
    );
  }

  String get _headerTitle {
    final edit = _edit;
    if (edit == null) return 'Registrar movimiento';
    return switch (edit.kind) {
      TransactionEditKind.standalone => 'Editar movimiento',
      TransactionEditKind.singleOccurrence => 'Editar esta ocurrencia',
      TransactionEditKind.thisAndFollowing => 'Editar esta y las siguientes',
    };
  }

  String get _submitLabel {
    if (_saving) return 'Guardando...';
    if (!_isEditing) return 'Guardar movimiento';
    return 'Guardar cambios';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = _availableAccounts;
    final conceptOption = _currentConceptOption;
    final availableConcepts = _availableConceptOptions;

    final frequencyOptions = _isThisAndFollowingEdit
        ? RecurrenceFrequency.values
              .where((f) => f != RecurrenceFrequency.once)
              .toList()
        : RecurrenceFrequency.values;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
          child: Row(
            children: <Widget>[
              Icon(
                _isEditing ? Icons.edit_outlined : Icons.add_circle_outline,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _headerTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close),
                tooltip: 'Cerrar',
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Flexible(
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (!_isSingleOccurrenceEdit) ...<Widget>[
                    SegmentedButton<_FormMode>(
                      segments: const <ButtonSegment<_FormMode>>[
                        ButtonSegment<_FormMode>(
                          value: _FormMode.conceptMovement,
                          label: Text('Ingreso / Gasto'),
                          icon: Icon(Icons.account_tree_outlined),
                        ),
                        ButtonSegment<_FormMode>(
                          value: _FormMode.transfer,
                          label: Text('Transferencia'),
                          icon: Icon(Icons.swap_horiz),
                        ),
                      ],
                      selected: <_FormMode>{_mode},
                      onSelectionChanged: (selection) {
                        setState(() => _mode = selection.first);
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Fecha
                  InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(12),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: _isThisAndFollowingEdit
                            ? 'Fecha desde la cual aplica'
                            : 'Fecha',
                        prefixIcon: const Icon(Icons.calendar_today_outlined),
                        border: const OutlineInputBorder(),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            WeekCalculator.formatShortDate(_selectedDate),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            WeekCalculator.weekOf(_selectedDate)
                                .formatHeaderRange(),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Frecuencia / Recurrencia visible justo debajo de la fecha
                  if (_showRecurrenceControls) ...<Widget>[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<RecurrenceFrequency>(
                      key: const ValueKey<String>('tx_form_frequency'),
                      isExpanded: true,
                      value: _frequency,
                      decoration: const InputDecoration(
                        labelText: 'Frecuencia / Recurrencia',
                        prefixIcon: Icon(Icons.repeat),
                        border: OutlineInputBorder(),
                      ),
                      items: frequencyOptions
                          .map(
                            (freq) => DropdownMenuItem<RecurrenceFrequency>(
                              value: freq,
                              child: Text(freq.labelEs),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            _frequency = value;
                            if (!_statusTouchedByUser) {
                              if (value != RecurrenceFrequency.once) {
                                _status = TransactionStatus.projected;
                              } else if (!_isEditing) {
                                _status =
                                    WeekCalculator.compareDates(
                                          _selectedDate,
                                          widget.viewModel.today,
                                        ) <=
                                        0
                                    ? TransactionStatus.actual
                                    : TransactionStatus.projected;
                              }
                            }
                          });
                        }
                      },
                    ),
                    if (_frequency == RecurrenceFrequency.semiMonthly) ...<Widget>[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          ActionChip(
                            label: const Text('Días 1 y 15'),
                            onPressed: () {
                              setState(() {
                                _semiMonthlyDay1Controller.text = '1';
                                _semiMonthlyDay2Controller.text = '15';
                              });
                            },
                          ),
                          ActionChip(
                            label: const Text('Días 15 y 30 (fin de mes)'),
                            onPressed: () {
                              setState(() {
                                _semiMonthlyDay1Controller.text = '15';
                                _semiMonthlyDay2Controller.text = '30';
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextFormField(
                              key: const ValueKey<String>(
                                'tx_form_semimonthly_day1',
                              ),
                              controller: _semiMonthlyDay1Controller,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: '1er día del mes',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              validator: (v) {
                                final d = int.tryParse((v ?? '').trim());
                                if (d == null || d < 1 || d > 31) {
                                  return '1 a 31';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              key: const ValueKey<String>(
                                'tx_form_semimonthly_day2',
                              ),
                              controller: _semiMonthlyDay2Controller,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: '2do día del mes',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              validator: (v) {
                                final d = int.tryParse((v ?? '').trim());
                                if (d == null || d < 1 || d > 31) {
                                  return '1 a 31';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_frequency == RecurrenceFrequency.everyXDays) ...<Widget>[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _intervalDaysController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Cada cuántos días',
                          prefixIcon: Icon(Icons.timelapse),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final parsed = int.tryParse((value ?? '').trim());
                          if (parsed == null || parsed <= 0) {
                            return 'Ingresa un número entero mayor a 0';
                          }
                          return null;
                        },
                      ),
                    ],
                    if (_frequency != RecurrenceFrequency.once) ...<Widget>[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<_RecurrenceEndMode>(
                        isExpanded: true,
                        value: _endMode,
                        decoration: const InputDecoration(
                          labelText: 'Finalización de la serie',
                          prefixIcon: Icon(Icons.event_available_outlined),
                          border: OutlineInputBorder(),
                        ),
                        items: const <DropdownMenuItem<_RecurrenceEndMode>>[
                          DropdownMenuItem(
                            value: _RecurrenceEndMode.never,
                            child: Text('Sin fecha de fin'),
                          ),
                          DropdownMenuItem(
                            value: _RecurrenceEndMode.onDate,
                            child: Text('Hasta una fecha'),
                          ),
                          DropdownMenuItem(
                            value: _RecurrenceEndMode.afterCount,
                            child: Text('Número de repeticiones'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _endMode = value);
                          }
                        },
                      ),
                      if (_endMode == _RecurrenceEndMode.onDate) ...<Widget>[
                        const SizedBox(height: 12),
                        InkWell(
                          onTap: _pickEndDate,
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Fecha de fin',
                              prefixIcon: Icon(Icons.event),
                              border: OutlineInputBorder(),
                            ),
                            child: Text(
                              _endDate == null
                                  ? 'Seleccionar fecha...'
                                  : WeekCalculator.formatShortDate(_endDate!),
                            ),
                          ),
                        ),
                      ],
                      if (_endMode == _RecurrenceEndMode.afterCount) ...<Widget>[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _maxOccurrencesController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Cantidad de repeticiones',
                            prefixIcon: Icon(Icons.numbers),
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) {
                            final parsed = int.tryParse((value ?? '').trim());
                            if (parsed == null || parsed <= 0) {
                              return 'Ingresa un número entero mayor a 0';
                            }
                            return null;
                          },
                        ),
                      ],
                    ],
                  ],
                  const SizedBox(height: 14),

                  // Concepto (Macro-categoría -> Categoría -> Subcategoría -> Concepto)
                  if (_mode == _FormMode.conceptMovement) ...<Widget>[
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: availableConcepts.any(
                              (o) => o.concept.id == _selectedConceptId,
                            )
                          ? _selectedConceptId
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'Concepto',
                        prefixIcon: Icon(Icons.label_outline),
                        border: OutlineInputBorder(),
                      ),
                      items: availableConcepts
                          .map(
                            (opt) => DropdownMenuItem<String>(
                              value: opt.concept.id,
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    CategoryIcons.fromCodePoint(
                                      opt.subcategory.iconCodePoint ??
                                          opt.category.iconCodePoint ??
                                          opt.macroCategory.iconCodePoint,
                                    ),
                                    size: 16,
                                    color: Color(opt.macroCategory.colorValue),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      opt.category.name.trim().toLowerCase() ==
                                              opt.subcategory.name
                                                  .trim()
                                                  .toLowerCase()
                                          ? '${opt.concept.name} (${opt.category.name})'
                                          : '${opt.concept.name} (${opt.category.name} › ${opt.subcategory.name})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        setState(() => _selectedConceptId = value);
                      },
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Selecciona un concepto';
                        }
                        return null;
                      },
                    ),
                    if (conceptOption != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (conceptOption.macroCategory.type ==
                                            MacroCategoryType.income
                                        ? const Color(0xFF1B8A5A)
                                        : const Color(0xFFC62828))
                                    .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            conceptOption.category.name.trim().toLowerCase() ==
                                    conceptOption.subcategory.name
                                        .trim()
                                        .toLowerCase()
                                ? '${conceptOption.macroCategory.type.labelEs} · '
                                      '${conceptOption.macroCategory.name} › '
                                      '${conceptOption.category.name}'
                                : '${conceptOption.macroCategory.type.labelEs} · '
                                      '${conceptOption.macroCategory.name} › '
                                      '${conceptOption.category.name} › '
                                      '${conceptOption.subcategory.name}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color:
                                  conceptOption.macroCategory.type ==
                                      MacroCategoryType.income
                                  ? const Color(0xFF1B8A5A)
                                  : const Color(0xFFC62828),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                  ],

                  // Monto en CAD
                  TextFormField(
                    key: const ValueKey<String>('tx_form_amount'),
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Monto (CAD)',
                      hintText: 'Ej. 250.00',
                      prefixText: r'CA$ ',
                      prefixIcon: Icon(Icons.payments_outlined),
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final cents = Money.tryParseToCents(value ?? '');
                      if (cents == null || cents <= 0) {
                        return 'Ingresa un monto mayor que 0';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  // Descripción
                  TextFormField(
                    key: const ValueKey<String>('tx_form_description'),
                    controller: _descriptionController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Descripción',
                      hintText: _mode == _FormMode.transfer
                          ? 'Ej. Pago Tarjeta de Crédito'
                          : 'Ej. Compra semanal supermercado',
                      prefixIcon: const Icon(Icons.notes_outlined),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Cuenta(s)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: _selectedAccountId,
                    decoration: InputDecoration(
                      labelText: _mode == _FormMode.transfer
                          ? 'Cuenta origen'
                          : 'Cuenta',
                      prefixIcon: const Icon(
                        Icons.account_balance_wallet_outlined,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    items: accounts
                        .map(
                          (acc) => DropdownMenuItem<String>(
                            value: acc.id,
                            child: Text(
                              acc.isArchived
                                  ? '${acc.name} (${acc.type.labelEs} · Archivada)'
                                  : '${acc.name} (${acc.type.labelEs})',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedAccountId = value);
                      }
                    },
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Selecciona una cuenta';
                      }
                      return null;
                    },
                  ),

                  if (_mode == _FormMode.transfer) ...<Widget>[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: _selectedDestinationAccountId,
                      decoration: const InputDecoration(
                        labelText: 'Cuenta destino',
                        prefixIcon: Icon(Icons.account_balance_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: accounts
                          .map(
                            (acc) => DropdownMenuItem<String>(
                              value: acc.id,
                              child: Text(
                                acc.isArchived
                                    ? '${acc.name} (${acc.type.labelEs} · Archivada)'
                                    : '${acc.name} (${acc.type.labelEs})',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        setState(() => _selectedDestinationAccountId = value);
                      },
                      validator: (value) {
                        if (value == null) {
                          return 'Selecciona una cuenta destino';
                        }
                        if (value == _selectedAccountId) {
                          return 'Debe ser diferente a la cuenta origen';
                        }
                        return null;
                      },
                    ),
                  ],

                  const SizedBox(height: 14),

                  // Estado: Proyectado vs Realizado
                  Text(
                    'Estado',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<TransactionStatus>(
                    segments: const <ButtonSegment<TransactionStatus>>[
                      ButtonSegment<TransactionStatus>(
                        value: TransactionStatus.projected,
                        label: Text('Proyectado'),
                        icon: Icon(Icons.schedule),
                      ),
                      ButtonSegment<TransactionStatus>(
                        value: TransactionStatus.actual,
                        label: Text('Realizado'),
                        icon: Icon(Icons.check_circle_outline),
                      ),
                    ],
                    selected: <TransactionStatus>{_status},
                    onSelectionChanged: (selection) {
                      setState(() {
                        _statusTouchedByUser = true;
                        _status = selection.first;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey<String>('tx_form_submit'),
              onPressed: _saving ? null : _submit,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_submitLabel),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
