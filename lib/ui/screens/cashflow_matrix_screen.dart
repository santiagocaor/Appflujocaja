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
    final isCompact = MediaQuery.sizeOf(context).width < _compactBreakpoint;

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
        data: (vm) => isCompact
            ? FloatingActionButton(
                key: const ValueKey<String>('add_movement_fab'),
                tooltip: 'Agregar movimiento',
                onPressed: () => showQuickTransactionForm(
                  context: context,
                  viewModel: vm,
                ),
                child: const Icon(Icons.add_rounded),
              )
            : FloatingActionButton.extended(
                key: const ValueKey<String>('add_movement_fab'),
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
        data: (vm) => _MatrixBody(
          viewModel: vm,
          isWide: isWide,
          isCompact: isCompact,
        ),
      ),
    );
  }
}

/// Ancho por debajo del cual la pantalla usa el diseño compacto de móvil.
const double _compactBreakpoint = 760;

/// Cuerpo de la matriz. En móvil la cabecera de controles se oculta al
/// desplazar la tabla hacia abajo (queda una franja con el mes) para dejar
/// más filas visibles, y vuelve al regresar arriba o al tocar la franja.
class _MatrixBody extends ConsumerStatefulWidget {
  const _MatrixBody({
    required this.viewModel,
    required this.isWide,
    required this.isCompact,
  });

  final MatrixViewModel viewModel;
  final bool isWide;
  final bool isCompact;

  @override
  ConsumerState<_MatrixBody> createState() => _MatrixBodyState();
}

class _MatrixBodyState extends ConsumerState<_MatrixBody> {
  /// Desplazamiento vertical a partir del cual se oculta la cabecera.
  static const double _hideAfterOffset = 24;

  bool _controlsHidden = false;

  bool _onScroll(ScrollUpdateNotification notification) {
    if (!widget.isCompact || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final pixels = notification.metrics.pixels;
    final delta = notification.scrollDelta ?? 0;
    if (!_controlsHidden && delta > 0 && pixels > _hideAfterOffset) {
      setState(() => _controlsHidden = true);
    } else if (_controlsHidden && pixels <= 0) {
      setState(() => _controlsHidden = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final isWide = widget.isWide;
    final isCompact = widget.isCompact;
    final mode = ref.watch(matrixValueModeProvider);
    final hideControls = isCompact && _controlsHidden;

    return Column(
      children: <Widget>[
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: hideControls
              ? _CollapsedControlsBar(
                  viewModel: vm,
                  mode: mode,
                  onExpand: () => setState(() => _controlsHidden = false),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _MonthSelectorHeader(
                      viewModel: vm,
                      isCompact: isCompact,
                      onPrevious: () => ref
                          .read(selectedMatrixMonthProvider.notifier)
                          .previousMonth(),
                      onNext: () => ref
                          .read(selectedMatrixMonthProvider.notifier)
                          .nextMonth(),
                    ),
                    if (mode != MatrixValueMode.projected)
                      _MonthPlanBar(viewModel: vm, isCompact: isCompact),
                  ],
                ),
        ),
        Expanded(
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: _onScroll,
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
        ),
        _LegendFooter(
          startDate: vm.settings.startDate,
          isCompact: isCompact,
        ),
      ],
    );
  }
}

/// Franja que queda en móvil cuando la cabecera de controles está oculta.
class _CollapsedControlsBar extends StatelessWidget {
  const _CollapsedControlsBar({
    required this.viewModel,
    required this.mode,
    required this.onExpand,
  });

  final MatrixViewModel viewModel;
  final MatrixValueMode mode;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: AppTheme.surfaceCard,
      child: InkWell(
        key: const ValueKey<String>('show_matrix_controls'),
        onTap: onExpand,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(
                  '${viewModel.month.title} · '
                  '${_ValueModeBar.shortLabel(mode)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.expand_more_rounded,
                size: 20,
                color: AppTheme.brandPrimary,
              ),
              const SizedBox(width: 2),
              Text(
                'Controles',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppTheme.brandPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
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
    required this.isCompact,
    required this.onPrevious,
    required this.onNext,
  });

  final MatrixViewModel viewModel;
  final bool isCompact;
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
    if (allGroups.isEmpty) return 3;

    final allMacros = <String>{
      for (final m in allGroups) 'macro_${m.macroCategory.id}',
    };
    final allCats = <String>{
      for (final m in allGroups)
        for (final c in m.categories) 'cat_${c.category.id}',
    };

    bool matchesSet(Set<String> target) =>
        collapsedNodes.length == target.length &&
        collapsedNodes.containsAll(target);

    final level1Set = <String>{...allMacros, ...allCats};

    if (collapsedNodes.isEmpty) return 3;
    if (allCats.isNotEmpty && matchesSet(allCats)) return 2;
    if (allMacros.isNotEmpty && matchesSet(level1Set)) return 1;
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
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
            constraints: BoxConstraints(minWidth: isCompact ? 180 : 148),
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

    final realPill = _KpiPill(
      icon: Icons.verified_outlined,
      label: isCompact ? 'Saldo real hoy' : 'Saldo Real Hoy',
      value: Money.format(viewModel.realBalanceTodayCents),
      accentColor: isRealNeg ? AppTheme.expense : AppTheme.income,
      softBg: isRealNeg ? AppTheme.expenseSoft : AppTheme.incomeSoft,
    );
    final projectedPill = _KpiPill(
      icon: isProjAlert
          ? Icons.warning_amber_rounded
          : Icons.trending_up_rounded,
      label: isCompact ? 'Fin de mes (proy.)' : 'Proyectado Fin de Mes',
      value: Money.format(viewModel.projectedEndOfMonthCents),
      accentColor: isProjAlert ? AppTheme.expense : AppTheme.brandPrimary,
      softBg: isProjAlert ? AppTheme.expenseSoft : const Color(0xFFEFF6FA),
    );

    final groupingBar = _GroupingLevelBar(
      activeLevel: activeLevel,
      compact: isCompact,
      onSelectLevel: (level) => ref
          .read(collapsedNodesProvider.notifier)
          .applyGroupingLevel(level, viewModel),
    );
    final valueModeBar = _ValueModeBar(
      activeMode: ref.watch(matrixValueModeProvider),
      compact: isCompact,
      onSelect: (mode) =>
          ref.read(matrixValueModeProvider.notifier).select(mode),
    );

    const headerDecoration = BoxDecoration(
      color: AppTheme.surfaceCard,
      border: Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
    );

    if (isCompact) {
      // Móvil: todo centrado y en el menor alto posible.
      return Container(
        width: double.infinity,
        decoration: headerDecoration,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            monthNavigation,
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[groupingBar, valueModeBar],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(child: realPill),
                const SizedBox(width: 8),
                Expanded(child: projectedPill),
              ],
            ),
          ],
        ),
      );
    }

    final kpiChips = Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: <Widget>[realPill, projectedPill],
    );

    return Container(
      width: double.infinity,
      decoration: headerDecoration,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
              valueModeBar,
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
    this.compact = false,
  });

  final int? activeLevel;
  final ValueChanged<int> onSelectLevel;

  /// En móvil se oculta el texto "Agrupar:" (queda el ícono).
  final bool compact;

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
          label: 'Todo',
          tooltip: 'Expandir todos los niveles (hasta Conceptos)',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 6, vertical: 4),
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
            padding: EdgeInsets.only(
              left: compact ? 2 : 4,
              right: compact ? 0 : 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.layers_outlined,
                  size: 14,
                  color: AppTheme.textSecondary,
                ),
                if (!compact) ...<Widget>[
                  const SizedBox(width: 4),
                  Text(
                    'Agrupar:',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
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
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 6 : 9,
                    vertical: compact ? 6 : 5,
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
  const _ValueModeBar({
    required this.activeMode,
    required this.onSelect,
    this.compact = false,
  });

  final MatrixValueMode activeMode;
  final ValueChanged<MatrixValueMode> onSelect;

  /// En móvil se oculta el texto "Ver:" (queda el ícono).
  final bool compact;

  static String shortLabel(MatrixValueMode mode) => switch (mode) {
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
      padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 6, vertical: 4),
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
            padding: EdgeInsets.only(
              left: compact ? 2 : 4,
              right: compact ? 0 : 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.compare_arrows_rounded,
                  size: 14,
                  color: AppTheme.textSecondary,
                ),
                if (!compact) ...<Widget>[
                  const SizedBox(width: 4),
                  Text(
                    'Ver:',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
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
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 6 : 9,
                    vertical: compact ? 6 : 5,
                  ),
                  decoration: BoxDecoration(
                    color: activeMode == mode
                        ? AppTheme.brandPrimary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    shortLabel(mode),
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
  const _MonthPlanBar({required this.viewModel, this.isCompact = false});

  final MatrixViewModel viewModel;
  final bool isCompact;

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
        ? (isCompact
              ? ' Dif. = Real − Plan.'
              : ' Diferencia = Real − Plan, solo en semanas ya iniciadas.')
        : '';
    final note = isCompact
        ? ''
        : ' El resumen superior sigue mostrando la proyección.';
    final textStyle = theme.textTheme.labelSmall?.copyWith(
      color: plan == null ? AppTheme.warning : AppTheme.textSecondary,
      fontWeight: FontWeight.w600,
    );
    final captureButton = TextButton.icon(
      key: const ValueKey<String>('capture_month_plan_button'),
      onPressed: () => _confirmAndCapture(context, ref),
      icon: const Icon(Icons.push_pin_outlined, size: 16),
      label: Text(
        plan == null
            ? 'Fijar plan'
            : (isCompact ? 'Volver a fijar' : 'Volver a fijar el plan'),
      ),
      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
    );

    if (isCompact) {
      return Container(
        key: const ValueKey<String>('month_plan_bar'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
        decoration: const BoxDecoration(
          color: Color(0xFFF5F8FB),
          border: Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(child: Text('$status$hint', style: textStyle)),
            captureButton,
          ],
        ),
      );
    }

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
          Text('$status$hint$note', style: textStyle),
          captureButton,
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
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: accentColor,
                      fontFeatures: AppTheme.tabularNumbers,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendFooter extends StatelessWidget {
  const _LegendFooter({required this.startDate, this.isCompact = false});

  final DateTime startDate;

  /// En móvil se omite la ayuda "Toca una celda…" para ganar espacio.
  final bool isCompact;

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
          if (!isCompact)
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
