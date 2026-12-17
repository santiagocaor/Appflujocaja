import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../providers/cashflow_providers.dart';
import '../../providers/dashboard_providers.dart';
import '../widgets/cashflow_matrix_table.dart';
import '../widgets/quick_transaction_form.dart';
import 'categories_screen.dart';
import 'dashboard_screen.dart';
import 'settings_screen.dart';

class CashflowMatrixScreen extends ConsumerWidget {
  const CashflowMatrixScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMonth = ref.watch(selectedMatrixMonthProvider);
    final matrixAsync = ref.watch(matrixViewModelProvider);
    final alertCount = ref.watch(
      dashboardViewModelProvider.select(
        (async) => async.valueOrNull?.criticalAlertCount ?? 0,
      ),
    );
    final today = ref.watch(todayProvider);
    final todayMonth = WeekCalculator.matrixMonthForDate(today);
    final isCurrentMonth =
        selectedMonth.year == todayMonth.year &&
        selectedMonth.month == todayMonth.month;

    final theme = Theme.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 56,
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: <Color>[
                    AppTheme.brandPrimary,
                    AppTheme.brandPrimaryLight,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(10),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x260B3B4E),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(
                Icons.account_balance_wallet_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 11),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Flexible(
                    child: Text(
                      'Flujo de Caja Semanal',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        letterSpacing: -0.35,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isWide) ...<Widget>[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.brandPrimary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppTheme.brandPrimary.withValues(alpha: 0.16),
                        ),
                      ),
                      child: const Text(
                        Money.currencyCode,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.brandPrimary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        actions: <Widget>[
          if (!isCurrentMonth)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: OutlinedButton.icon(
                onPressed: () =>
                    ref.read(selectedMatrixMonthProvider.notifier).goToToday(),
                icon: const Icon(Icons.today_rounded, size: 16),
                label: const Text('Hoy'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          _AppBarActionTile(
            buttonKey: const ValueKey<String>('open_dashboard_button'),
            tooltip: 'Dashboard y alertas',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DashboardScreen(),
                ),
              );
            },
            icon: Badge.count(
              isLabelVisible: alertCount > 0,
              count: alertCount,
              backgroundColor: AppTheme.expense,
              child: const Icon(Icons.insights_rounded, size: 20),
            ),
          ),
          const SizedBox(width: 6),
          _AppBarActionTile(
            buttonKey: const ValueKey<String>('open_categories_button'),
            tooltip: 'Macro-categorías y conceptos',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CategoriesScreen(),
                ),
              );
            },
            icon: const Icon(Icons.account_tree_outlined, size: 20),
          ),
          const SizedBox(width: 6),
          _AppBarActionTile(
            buttonKey: const ValueKey<String>('open_settings_button'),
            tooltip: 'Configuración',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.settings_outlined, size: 20),
          ),
          const SizedBox(width: 12),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      floatingActionButton: matrixAsync.maybeWhen(
        data: (vm) => FloatingActionButton.extended(
          onPressed: () => showQuickTransactionForm(
            context: context,
            viewModel: vm,
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Movimiento'),
        ),
        orElse: () => null,
      ),
      body: matrixAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Error cargando flujo de caja: $err',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ),
        data: (vm) => Column(
          children: <Widget>[
            _MonthSelectorHeader(
              viewModel: vm,
              onPrevious: () => ref
                  .read(selectedMatrixMonthProvider.notifier)
                  .previousMonth(),
              onNext: () =>
                  ref.read(selectedMatrixMonthProvider.notifier).nextMonth(),
            ),
            if (ref.watch(matrixValueModeProvider) != MatrixValueMode.projected)
              _MonthPlanBar(viewModel: vm),
            Expanded(
              child: Padding(
                padding: isWide
                    ? const EdgeInsets.fromLTRB(14, 8, 14, 6)
                    : EdgeInsets.zero,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: isWide
                      ? AppTheme.cardDecoration(radius: 16)
                      : const BoxDecoration(
                          color: AppTheme.surfaceCard,
                          border: Border(
                            top: BorderSide(color: AppTheme.borderSubtle),
                          ),
                        ),
                  child: CashflowMatrixTable(viewModel: vm),
                ),
              ),
            ),
            _LegendFooter(startDate: vm.settings.startDate),
          ],
        ),
      ),
    );
  }
}

class _AppBarActionTile extends StatelessWidget {
  const _AppBarActionTile({
    required this.buttonKey,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  final Key buttonKey;
  final String tooltip;
  final VoidCallback onPressed;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: IconButton(
        key: buttonKey,
        onPressed: onPressed,
        icon: icon,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        color: AppTheme.textPrimary,
      ),
    );
  }
}

class _MonthSelectorHeader extends ConsumerWidget {
  const _MonthSelectorHeader({
    required this.viewModel,
    required this.onPrevious,
    required this.onNext,
  });

  final MatrixViewModel viewModel;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  int? _activeGroupingLevel(Set<String> collapsedNodes) {
    if (collapsedNodes.contains('section_income') ||
        collapsedNodes.contains('section_expense')) {
      return null;
    }

    final allGroups = <MacroCategoryGroup>[
      ...viewModel.incomeGroups,
      ...viewModel.expenseGroups,
    ];
    if (allGroups.isEmpty) return 4;

    final allMacros = <String>{
      for (final m in allGroups) 'macro_${m.macroCategory.id}',
    };
    final allCats = <String>{
      for (final m in allGroups)
        for (final c in m.categories) 'cat_${c.category.id}',
    };
    final allSubs = <String>{
      for (final m in allGroups)
        for (final c in m.categories)
          for (final s in c.subcategories) 'sub_${s.subcategory.id}',
    };

    bool matchesSet(Set<String> target) =>
        collapsedNodes.length == target.length &&
        collapsedNodes.containsAll(target);

    final level1Set = <String>{...allMacros, ...allCats, ...allSubs};
    final level2Set = <String>{...allCats, ...allSubs};
    final level3Set = allSubs;

    if (collapsedNodes.isEmpty) return 4;
    if (allSubs.isNotEmpty && matchesSet(level3Set)) return 3;
    if (allCats.isNotEmpty && matchesSet(level2Set)) return 2;
    if (allMacros.isNotEmpty && matchesSet(level1Set)) return 1;
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 760;
    final collapsedNodes = ref.watch(collapsedNodesProvider);
    final activeLevel = _activeGroupingLevel(collapsedNodes);

    final monthNavigation = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            tooltip: 'Mes anterior',
            visualDensity: VisualDensity.compact,
            color: AppTheme.brandPrimary,
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 148),
            child: Text(
              viewModel.month.title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
                letterSpacing: -0.3,
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded, size: 20),
            tooltip: 'Mes siguiente',
            visualDensity: VisualDensity.compact,
            color: AppTheme.brandPrimary,
          ),
        ],
      ),
    );

    final isRealNeg = viewModel.realBalanceTodayCents < 0;
    final isProjAlert =
        viewModel.projectedEndOfMonthCents <
        viewModel.settings.lowBalanceThresholdCents;

    final kpiChips = Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: isWide ? WrapAlignment.end : WrapAlignment.center,
      children: <Widget>[
        _KpiPill(
          icon: Icons.verified_outlined,
          label: 'Saldo Real Hoy',
          value: Money.format(viewModel.realBalanceTodayCents),
          accentColor: isRealNeg ? AppTheme.expense : AppTheme.income,
          softBg: isRealNeg ? AppTheme.expenseSoft : AppTheme.incomeSoft,
        ),
        _KpiPill(
          icon: isProjAlert
              ? Icons.warning_amber_rounded
              : Icons.trending_up_rounded,
          label: 'Proyectado Fin de Mes',
          value: Money.format(viewModel.projectedEndOfMonthCents),
          accentColor: isProjAlert ? AppTheme.expense : AppTheme.brandPrimary,
          softBg: isProjAlert
              ? AppTheme.expenseSoft
              : const Color(0xFFEFF6FA),
        ),
      ],
    );

    final groupingBar = _GroupingLevelBar(
      activeLevel: activeLevel,
      onSelectLevel: (level) => ref
          .read(collapsedNodesProvider.notifier)
          .applyGroupingLevel(level, viewModel),
    );

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppTheme.surfaceCard,
        border: Border(
          bottom: BorderSide(color: AppTheme.borderSubtle),
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: isWide ? 8 : 8,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: <Widget>[
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              monthNavigation,
              groupingBar,
              _ValueModeBar(
                activeMode: ref.watch(matrixValueModeProvider),
                onSelect: (mode) =>
                    ref.read(matrixValueModeProvider.notifier).select(mode),
              ),
            ],
          ),
          kpiChips,
        ],
      ),
    );
  }
}

class _GroupingLevelBar extends StatelessWidget {
  const _GroupingLevelBar({
    required this.activeLevel,
    required this.onSelectLevel,
  });

  final int? activeLevel;
  final ValueChanged<int> onSelectLevel;

  static const List<({int level, String label, String tooltip})> _options =
      <({int level, String label, String tooltip})>[
        (
          level: 1,
          label: 'Macro',
          tooltip: 'Agrupar por Macro-categoría (Nivel 1)',
        ),
        (
          level: 2,
          label: 'Cat.',
          tooltip: 'Mostrar hasta Categoría (Nivel 2)',
        ),
        (
          level: 3,
          label: 'Sub.',
          tooltip: 'Mostrar hasta Subcategoría (Nivel 3)',
        ),
        (
          level: 4,
          label: 'Todo',
          tooltip: 'Expandir todos los niveles (hasta Conceptos)',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        runSpacing: 4,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.layers_outlined,
                  size: 14,
                  color: AppTheme.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  'Agrupar:',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          for (final opt in _options)
            Tooltip(
              message: opt.tooltip,
              child: InkWell(
                key: ValueKey<String>('group_level_${opt.level}'),
                onTap: () => onSelectLevel(opt.level),
                borderRadius: BorderRadius.circular(8),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: activeLevel == opt.level
                        ? AppTheme.brandPrimary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    opt.label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: activeLevel == opt.level
                          ? Colors.white
                          : AppTheme.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Selector Proyectado / Plan / Real / Diferencia de las filas de la matriz.
class _ValueModeBar extends StatelessWidget {
  const _ValueModeBar({required this.activeMode, required this.onSelect});

  final MatrixValueMode activeMode;
  final ValueChanged<MatrixValueMode> onSelect;

  static String _shortLabel(MatrixValueMode mode) => switch (mode) {
    MatrixValueMode.projected => 'Proy.',
    MatrixValueMode.plan => 'Plan',
    MatrixValueMode.actual => 'Real',
    MatrixValueMode.difference => 'Dif.',
  };

  static String _tooltip(MatrixValueMode mode) => switch (mode) {
    MatrixValueMode.projected =>
      'Proyección vigente: movimientos proyectados y realizados',
    MatrixValueMode.plan => 'Plan fijado del mes',
    MatrixValueMode.actual => 'Solo movimientos marcados como Realizados',
    MatrixValueMode.difference =>
      'Real − Plan en las semanas que ya empezaron',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        runSpacing: 4,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.compare_arrows_rounded,
                  size: 14,
                  color: AppTheme.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  'Ver:',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          for (final mode in MatrixValueMode.values)
            Tooltip(
              message: _tooltip(mode),
              child: InkWell(
                key: ValueKey<String>('value_mode_${mode.name}'),
                onTap: () => onSelect(mode),
                borderRadius: BorderRadius.circular(8),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: activeMode == mode
                        ? AppTheme.brandPrimary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _shortLabel(mode),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: activeMode == mode
                          ? Colors.white
                          : AppTheme.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Franja con el estado del plan del mes y el botón para (volver a) fijarlo.
class _MonthPlanBar extends ConsumerWidget {
  const _MonthPlanBar({required this.viewModel});

  final MatrixViewModel viewModel;

  Future<void> _confirmAndCapture(BuildContext context, WidgetRef ref) async {
    final plan = viewModel.monthPlan;
    final monthTitle = viewModel.month.title;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          plan == null ? 'Fijar plan de $monthTitle' : 'Volver a fijar el plan',
        ),
        content: Text(
          plan == null
              ? 'Se guardará como plan de $monthTitle lo que hoy muestra la '
                    'proyección de ese mes.'
              : 'El plan fijado el '
                    '${WeekCalculator.formatShortDate(plan.capturedOn)} se '
                    'reemplazará por lo que hoy muestra la proyección de '
                    '$monthTitle. Las diferencias se calcularán contra el '
                    'plan nuevo.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey<String>('confirm_capture_month_plan'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Fijar plan'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref
        .read(cashFlowDataProvider.notifier)
        .captureMonthPlan(viewModel.month.year, viewModel.month.month);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Plan de $monthTitle fijado.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final plan = viewModel.monthPlan;
    final mode = ref.watch(matrixValueModeProvider);
    final status = plan == null
        ? 'Este mes no tiene plan fijado.'
        : 'Plan fijado el ${WeekCalculator.formatShortDate(plan.capturedOn)}.';
    final hint = mode == MatrixValueMode.difference
        ? ' Diferencia = Real − Plan, solo en semanas ya iniciadas.'
        : '';

    return Container(
      key: const ValueKey<String>('month_plan_bar'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFFF5F8FB),
        border: Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: <Widget>[
          Text(
            '$status$hint El resumen superior sigue mostrando la proyección.',
            style: theme.textTheme.labelSmall?.copyWith(
              color: plan == null ? AppTheme.warning : AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextButton.icon(
            key: const ValueKey<String>('capture_month_plan_button'),
            onPressed: () => _confirmAndCapture(context, ref),
            icon: const Icon(Icons.push_pin_outlined, size: 16),
            label: Text(plan == null ? 'Fijar plan' : 'Volver a fijar el plan'),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          ),
        ],
      ),
    );
  }
}

class _KpiPill extends StatelessWidget {
  const _KpiPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.accentColor,
    required this.softBg,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color accentColor;
  final Color softBg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.22)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: softBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: accentColor),
          ),
          const SizedBox(width: 9),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                value,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                  fontFeatures: AppTheme.tabularNumbers,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendFooter extends StatelessWidget {
  const _LegendFooter({required this.startDate});

  final DateTime startDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceCard,
        border: Border(
          top: BorderSide(color: AppTheme.borderSubtle),
        ),
      ),
      child: Wrap(
        spacing: 18,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: AppTheme.brandAccent.withValues(alpha: 0.75),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Cursiva = incluye proyectados',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontStyle: FontStyle.italic,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          Text(
            'Inicio: ${WeekCalculator.formatShortDate(startDate)}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            'Toca una celda para ver detalle, confirmar o agregar',
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppTheme.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
