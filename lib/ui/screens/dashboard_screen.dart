import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../models/account_model.dart';
import '../../models/concept_model.dart';
import '../../models/transaction_model.dart';
import '../../providers/cashflow_providers.dart';
import '../../providers/dashboard_providers.dart';

/// Pantalla de Dashboard (Fase 4) con estética fintech ejecutiva.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMonth = ref.watch(selectedMatrixMonthProvider);
    final dashboardAsync = ref.watch(dashboardViewModelProvider);
    final today = ref.watch(todayProvider);
    final todayMonth = WeekCalculator.matrixMonthForDate(today);
    final isCurrentMonth =
        selectedMonth.year == todayMonth.year &&
        selectedMonth.month == todayMonth.month;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: const Text(
          'Dashboard',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        actions: <Widget>[
          if (!isCurrentMonth)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                onPressed: () =>
                    ref.read(selectedMatrixMonthProvider.notifier).goToToday(),
                icon: const Icon(Icons.today_rounded, size: 16),
                label: const Text('Hoy'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: dashboardAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Error cargando dashboard: $err',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ),
        data: (vm) => Column(
          children: <Widget>[
            _DashboardMonthBar(
              title: vm.month.title,
              criticalAlertCount: vm.criticalAlertCount,
              onPrevious: () => ref
                  .read(selectedMatrixMonthProvider.notifier)
                  .previousMonth(),
              onNext: () =>
                  ref.read(selectedMatrixMonthProvider.notifier).nextMonth(),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 900;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 36),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _KpiGrid(viewModel: vm),
                            const SizedBox(height: 18),
                            _AlertsSection(
                              viewModel: vm,
                              onConfirmOverdue: (tx) async {
                                await ref
                                    .read(cashFlowDataProvider.notifier)
                                    .toggleTransactionStatus(tx);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '"${tx.description}" marcado como Realizado',
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                            const SizedBox(height: 18),
                            const _PlanVsActualCard(),
                            const SizedBox(height: 18),
                            _BalanceTrendChartCard(viewModel: vm),
                            const SizedBox(height: 18),
                            if (isWide)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Expanded(
                                    flex: 6,
                                    child: _IncomeExpenseBarChartCard(
                                      viewModel: vm,
                                    ),
                                  ),
                                  const SizedBox(width: 18),
                                  Expanded(
                                    flex: 5,
                                    child: _ExpenseMacroPieCard(viewModel: vm),
                                  ),
                                ],
                              )
                            else ...<Widget>[
                              _IncomeExpenseBarChartCard(viewModel: vm),
                              const SizedBox(height: 18),
                              _ExpenseMacroPieCard(viewModel: vm),
                            ],
                            const SizedBox(height: 18),
                            _AccountsSummaryCard(viewModel: vm),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardMonthBar extends StatelessWidget {
  const _DashboardMonthBar({
    required this.title,
    required this.criticalAlertCount,
    required this.onPrevious,
    required this.onNext,
  });

  final String title;
  final int criticalAlertCount;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppTheme.surfaceCard,
        border: Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: <Widget>[
              Container(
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
                        title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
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
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: criticalAlertCount > 0
                      ? AppTheme.warningSoft
                      : AppTheme.incomeSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: (criticalAlertCount > 0
                            ? AppTheme.warning
                            : AppTheme.income)
                        .withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      criticalAlertCount > 0
                          ? Icons.notifications_active_outlined
                          : Icons.verified_outlined,
                      size: 15,
                      color: criticalAlertCount > 0
                          ? const Color(0xFFB45309)
                          : AppTheme.income,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      criticalAlertCount > 0
                          ? '$criticalAlertCount alerta(s) activa(s)'
                          : 'Sin alertas críticas',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: criticalAlertCount > 0
                            ? const Color(0xFFB45309)
                            : AppTheme.income,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.viewModel});

  final DashboardViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final threshold = viewModel.settings.lowBalanceThresholdCents;
    final cards = <Widget>[
      _KpiCard(
        key: const ValueKey<String>('kpi_real_today'),
        label: 'Saldo Real Hoy',
        value: Money.format(viewModel.realBalanceTodayCents),
        subtitle: 'Solo movimientos realizados',
        icon: Icons.account_balance_wallet_rounded,
        accentColor: viewModel.realBalanceTodayCents < 0
            ? AppTheme.expense
            : AppTheme.income,
        softBg: viewModel.realBalanceTodayCents < 0
            ? AppTheme.expenseSoft
            : AppTheme.incomeSoft,
      ),
      _KpiCard(
        key: const ValueKey<String>('kpi_projected_eom'),
        label: 'Proyectado Fin de Mes',
        value: Money.format(viewModel.projectedEndOfMonthCents),
        subtitle: viewModel.projectedEndOfMonthCents < threshold
            ? 'Bajo umbral (${Money.format(threshold)})'
            : 'Cierre de ${viewModel.month.title}',
        icon: Icons.trending_up_rounded,
        accentColor: viewModel.projectedEndOfMonthCents < threshold
            ? AppTheme.expense
            : AppTheme.brandPrimary,
        softBg: viewModel.projectedEndOfMonthCents < threshold
            ? AppTheme.expenseSoft
            : const Color(0xFFEFF6FA),
      ),
      _KpiCard(
        key: const ValueKey<String>('kpi_month_income'),
        label: 'Ingresos del Mes',
        value: Money.format(viewModel.monthIncomeCents),
        subtitle: '${viewModel.monthWeeklyBars.length} semanas del mes',
        icon: Icons.south_west_rounded,
        accentColor: AppTheme.income,
        softBg: AppTheme.incomeSoft,
      ),
      _KpiCard(
        key: const ValueKey<String>('kpi_month_expense'),
        label: 'Gastos del Mes',
        value: Money.format(viewModel.monthExpenseCents),
        subtitle:
            'Flujo neto: ${Money.format(viewModel.monthNetFlowCents, showPlusSign: true)}',
        icon: Icons.north_east_rounded,
        accentColor: AppTheme.expense,
        softBg: AppTheme.expenseSoft,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 840 ? 4 : 2;
        const spacing = 14.0;
        final itemWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map((card) => SizedBox(width: itemWidth, child: card))
              .toList(),
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.softBg,
  });

  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final Color softBg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: AppTheme.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 3.5,
            color: accentColor.withValues(alpha: 0.85),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 15, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: softBg,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(icon, size: 16, color: accentColor),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                    fontFeatures: AppTheme.tabularNumbers,
                    letterSpacing: -0.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppTheme.textSecondary,
                    fontFeatures: AppTheme.tabularNumbers,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertsSection extends StatelessWidget {
  const _AlertsSection({
    required this.viewModel,
    required this.onConfirmOverdue,
  });

  final DashboardViewModel viewModel;
  final Future<void> Function(TransactionModel tx) onConfirmOverdue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasAny =
        viewModel.overdueProjected.isNotEmpty ||
        viewModel.lowBalanceAlerts.isNotEmpty ||
        viewModel.budgetAlerts.isNotEmpty;

    if (!hasAny) {
      return Container(
        decoration: AppTheme.cardDecoration(
          color: AppTheme.incomeSoft,
          borderColor: AppTheme.income.withValues(alpha: 0.3),
          elevated: false,
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: <Widget>[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppTheme.income.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.verified_outlined,
                color: AppTheme.income,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Todo bajo control',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF065F46),
                    ),
                  ),
                  Text(
                    'No tienes proyectados vencidos, semanas bajo el umbral ni presupuestos excedidos en este período.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: const Color(0xFF047857),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (viewModel.overdueProjected.isNotEmpty) ...<Widget>[
          _OverdueProjectedCard(
            items: viewModel.overdueProjected,
            onConfirm: onConfirmOverdue,
          ),
          const SizedBox(height: 14),
        ],
        if (viewModel.lowBalanceAlerts.isNotEmpty) ...<Widget>[
          _LowBalanceAlertsCard(
            alerts: viewModel.lowBalanceAlerts,
            thresholdCents: viewModel.settings.lowBalanceThresholdCents,
          ),
          const SizedBox(height: 14),
        ],
        if (viewModel.budgetAlerts.isNotEmpty)
          _BudgetAlertsCard(alerts: viewModel.budgetAlerts),
      ],
    );
  }
}

class _OverdueProjectedCard extends StatelessWidget {
  const _OverdueProjectedCard({
    required this.items,
    required this.onConfirm,
  });

  final List<OverdueProjectedItem> items;
  final Future<void> Function(TransactionModel tx) onConfirm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey<String>('overdue_projected_card'),
      decoration: AppTheme.cardDecoration(
        borderColor: AppTheme.warning.withValues(alpha: 0.45),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.warningSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.schedule_rounded,
                  color: AppTheme.warning,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Proyectados vencidos (${items.length})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                    Text(
                      'Movimientos con fecha anterior a hoy pendientes de confirmar como realizados.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 10),
          for (var i = 0; i < items.length; i++) ...<Widget>[
            _buildRow(context, theme, items[i]),
            if (i < items.length - 1) const Divider(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    ThemeData theme,
    OverdueProjectedItem item,
  ) {
    final tx = item.transaction;
    final amountColor = switch (tx.type) {
      TransactionType.income => AppTheme.income,
      TransactionType.expense => AppTheme.expense,
      TransactionType.transfer => AppTheme.transfer,
    };

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tx.description,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${WeekCalculator.formatShortDate(tx.date)} '
          '(hace ${item.daysOverdue} día${item.daysOverdue == 1 ? '' : 's'}) · '
          '${item.hierarchyLabel} · ${item.accountLabel}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: AppTheme.textSecondary,
          ),
        ),
      ],
    );
    final amount = Text(
      Money.format(tx.amountCents),
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w800,
        color: amountColor,
        fontFeatures: AppTheme.tabularNumbers,
      ),
    );
    final confirmButton = FilledButton.icon(
      key: ValueKey<String>('confirm_overdue_${tx.id}'),
      onPressed: () => onConfirm(tx),
      icon: const Icon(Icons.check_rounded, size: 16),
      label: const Text('Confirmar'),
      style: FilledButton.styleFrom(
        backgroundColor: AppTheme.income,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        visualDensity: VisualDensity.compact,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // En pantallas angostas (móvil) el botón baja a su propia línea para
        // que la descripción y montos largos no desborden la fila.
        if (constraints.maxWidth < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: details),
                  const SizedBox(width: 10),
                  amount,
                ],
              ),
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerRight, child: confirmButton),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(child: details),
            const SizedBox(width: 10),
            amount,
            const SizedBox(width: 12),
            confirmButton,
          ],
        );
      },
    );
  }
}

class _LowBalanceAlertsCard extends StatelessWidget {
  const _LowBalanceAlertsCard({
    required this.alerts,
    required this.thresholdCents,
  });

  final List<LowBalanceAlertItem> alerts;
  final int thresholdCents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey<String>('low_balance_alerts_card'),
      decoration: AppTheme.cardDecoration(
        color: AppTheme.expenseSoft,
        borderColor: AppTheme.expense.withValues(alpha: 0.3),
        elevated: false,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.expense.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.warning_rounded,
                  color: AppTheme.expense,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Alertas de saldo bajo (${alerts.length} semana${alerts.length == 1 ? '' : 's'})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppTheme.expense,
                      ),
                    ),
                    Text(
                      'Semanas donde el Saldo Final proyectado cae bajo el umbral (${Money.format(thresholdCents)}).',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF7F1D1D),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: alerts.map((alert) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.expense.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      alert.week.formatHeaderRange(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    Text(
                      'Saldo: ${Money.format(alert.closingBalanceCents)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppTheme.expense,
                        fontFeatures: AppTheme.tabularNumbers,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _BudgetAlertsCard extends StatelessWidget {
  const _BudgetAlertsCard({required this.alerts});

  final List<BudgetAlertItem> alerts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exceededCount = alerts.where((a) => a.isExceeded).length;
    return Container(
      key: const ValueKey<String>('budget_alerts_card'),
      decoration: AppTheme.cardDecoration(
        borderColor: AppTheme.warning.withValues(alpha: 0.4),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.warningSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: AppTheme.warning,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  exceededCount > 0
                      ? 'Alertas de presupuesto ($exceededCount excedido${exceededCount == 1 ? '' : 's'})'
                      : 'Seguimiento de presupuestos (${alerts.length} cerca del límite)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < alerts.length; i++) ...<Widget>[
            _buildBudgetItem(theme, alerts[i]),
            if (i < alerts.length - 1) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _buildBudgetItem(ThemeData theme, BudgetAlertItem item) {
    final pct = (item.ratio * 100).round();
    final progressValue = item.ratio.clamp(0.0, 1.0);
    final isExceeded = item.isExceeded;
    final barColor = isExceeded ? AppTheme.warning : const Color(0xFFF59E0B);

    final week = item.week;
    final periodLabel = item.period == BudgetPeriod.weekly && week != null
        ? (week.dayCount < 7
              ? 'Semanal (${week.formatHeaderRange()} · '
                    '${week.dayCount} ${week.dayCount == 1 ? 'día' : 'días'})'
              : 'Semanal (${week.formatHeaderRange()})')
        : 'Mensual';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isExceeded ? AppTheme.warningSoft : AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: barColor.withValues(alpha: isExceeded ? 0.45 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.concept.name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      item.category.name.trim().toLowerCase() ==
                              item.subcategory.name.trim().toLowerCase()
                          ? '${item.macroCategory.name} › ${item.category.name} · $periodLabel'
                          : '${item.macroCategory.name} › ${item.category.name} › ${item.subcategory.name} · $periodLabel',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: barColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isExceeded ? 'Excedido ($pct%)' : '$pct% usado',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                    fontFeatures: AppTheme.tabularNumbers,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progressValue,
              minHeight: 7,
              backgroundColor: AppTheme.borderSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: <Widget>[
              Text(
                'Ejecutado: ${Money.format(item.spentCents)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                  fontFeatures: AppTheme.tabularNumbers,
                ),
              ),
              Text(
                'Límite: ${Money.format(item.budgetCents)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppTheme.textSecondary,
                  fontFeatures: AppTheme.tabularNumbers,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BalanceTrendChartCard extends StatelessWidget {
  const _BalanceTrendChartCard({required this.viewModel});

  final DashboardViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = viewModel.balanceTrendPoints;
    final threshold = viewModel.settings.lowBalanceThresholdCents.toDouble();

    return Container(
      key: const ValueKey<String>('balance_trend_chart_card'),
      decoration: AppTheme.cardDecoration(radius: 16),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.brandPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.show_chart_rounded,
                  color: AppTheme.brandPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Evolución del Saldo Final semanal',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Mes seleccionado + 4 semanas futuras (puntos rojos = bajo umbral).',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.expenseSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: AppTheme.expense.withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  'Umbral: ${Money.format(viewModel.settings.lowBalanceThresholdCents)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppTheme.expense,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTheme.tabularNumbers,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (points.isEmpty)
            const SizedBox(
              height: 180,
              child: Center(
                child: Text('Sin semanas posteriores a la fecha de inicio'),
              ),
            )
          else
            SizedBox(
              height: 235,
              child: _buildLineChart(theme, points, threshold),
            ),
        ],
      ),
    );
  }

  Widget _buildLineChart(
    ThemeData theme,
    List<WeeklyChartPoint> points,
    double threshold,
  ) {
    final values = <double>[
      ...points.map((p) => p.closingBalanceCents.toDouble()),
      threshold,
    ];
    var minY = values.reduce(math.min);
    var maxY = values.reduce(math.max);
    final span = (maxY - minY).abs();
    final pad = span == 0 ? 100000.0 : span * 0.18;
    minY -= pad;
    maxY += pad;

    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].closingBalanceCents.toDouble()),
    ];

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: points.length <= 1 ? 1.0 : (points.length - 1).toDouble(),
        minY: minY,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => const FlLine(
            color: AppTheme.borderSubtle,
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: <HorizontalLine>[
            HorizontalLine(
              y: threshold,
              color: AppTheme.expense.withValues(alpha: 0.7),
              strokeWidth: 1.5,
              dashArray: <int>[6, 4],
            ),
          ],
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 66,
              getTitlesWidget: (value, meta) {
                if (value == meta.min || value == meta.max) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    Money.formatCompact(value.round()),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppTheme.textSecondary,
                      fontFeatures: AppTheme.tabularNumbers,
                    ),
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              reservedSize: 30,
              getTitlesWidget: (value, meta) {
                final idx = value.round();
                if (idx < 0 || idx >= points.length) {
                  return const SizedBox.shrink();
                }
                final w = points[idx].week;
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    WeekCalculator.formatDayMonth(w.start),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      fontWeight: points[idx].isInSelectedMonth
                          ? FontWeight.w700
                          : FontWeight.w400,
                      color: points[idx].isBelowThreshold
                          ? AppTheme.expense
                          : AppTheme.textSecondary,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppTheme.textPrimary,
            getTooltipItems: (touchedSpots) => touchedSpots.map((spot) {
              final idx = spot.x.round().clamp(0, points.length - 1);
              final pt = points[idx];
              return LineTooltipItem(
                '${pt.week.formatHeaderRange()}\n${Money.format(pt.closingBalanceCents)}',
                const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  fontFeatures: AppTheme.tabularNumbers,
                ),
              );
            }).toList(),
          ),
        ),
        lineBarsData: <LineChartBarData>[
          LineChartBarData(
            spots: spots,
            isCurved: true,
            preventCurveOverShooting: true,
            color: AppTheme.brandPrimary,
            barWidth: 3,
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  AppTheme.brandPrimary.withValues(alpha: 0.18),
                  AppTheme.brandPrimary.withValues(alpha: 0.01),
                ],
              ),
            ),
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, _, _, index) {
                final isBelow = points[index].isBelowThreshold;
                return FlDotCirclePainter(
                  radius: isBelow ? 5.5 : 4,
                  color: isBelow ? AppTheme.expense : AppTheme.brandPrimary,
                  strokeWidth: 2,
                  strokeColor: Colors.white,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _IncomeExpenseBarChartCard extends StatelessWidget {
  const _IncomeExpenseBarChartCard({required this.viewModel});

  final DashboardViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bars = viewModel.monthWeeklyBars;
    var maxValue = 0.0;
    for (final b in bars) {
      maxValue = math.max(maxValue, b.incomeCents.toDouble());
      maxValue = math.max(maxValue, b.expenseCents.toDouble());
    }
    final maxY = maxValue == 0 ? 100000.0 : maxValue * 1.18;

    return Container(
      key: const ValueKey<String>('income_expense_bar_chart_card'),
      decoration: AppTheme.cardDecoration(radius: 16),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.brandPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.bar_chart_rounded,
                  color: AppTheme.brandPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Ingresos vs Gastos por semana',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Wrap(
            spacing: 14,
            children: <Widget>[
              _ChartLegendDot(color: AppTheme.income, label: 'Ingresos'),
              _ChartLegendDot(color: AppTheme.expense, label: 'Gastos'),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 225,
            child: BarChart(
              BarChartData(
                maxY: maxY,
                minY: 0,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: AppTheme.borderSubtle,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 62,
                      getTitlesWidget: (value, meta) {
                        if (value == meta.max) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(
                            Money.formatCompact(value.round()),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: AppTheme.textSecondary,
                              fontFeatures: AppTheme.tabularNumbers,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      getTitlesWidget: (value, meta) {
                        final idx = value.round();
                        if (idx < 0 || idx >= bars.length) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(
                            'Sem ${bars[idx].week.weekIndexInMonth}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => AppTheme.textPrimary,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final pt = bars[groupIndex];
                      final label = rodIndex == 0 ? 'Ingresos' : 'Gastos';
                      final cents = rodIndex == 0
                          ? pt.incomeCents
                          : pt.expenseCents;
                      return BarTooltipItem(
                        '${pt.week.formatHeaderRange()}\n$label: ${Money.format(cents)}',
                        const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          fontFeatures: AppTheme.tabularNumbers,
                        ),
                      );
                    },
                  ),
                ),
                barGroups: <BarChartGroupData>[
                  for (var i = 0; i < bars.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 5,
                      barRods: <BarChartRodData>[
                        BarChartRodData(
                          toY: bars[i].incomeCents.toDouble(),
                          color: AppTheme.income,
                          width: 14,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                        BarChartRodData(
                          toY: bars[i].expenseCents.toDouble(),
                          color: AppTheme.expense,
                          width: 14,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseMacroPieCard extends StatelessWidget {
  const _ExpenseMacroPieCard({required this.viewModel});

  final DashboardViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slices = viewModel.expenseSlicesByMacro;

    return Container(
      key: const ValueKey<String>('expense_macro_pie_card'),
      decoration: AppTheme.cardDecoration(radius: 16),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.brandPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.pie_chart_outline_rounded,
                  color: AppTheme.brandPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Gastos por Macro-categoría',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Distribución de gastos en ${viewModel.month.title}.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (slices.isEmpty)
            const SizedBox(
              height: 225,
              child: Center(
                child: Text('Sin gastos registrados en este mes'),
              ),
            )
          else ...<Widget>[
            SizedBox(
              height: 195,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  PieChart(
                    PieChartData(
                      centerSpaceRadius: 52,
                      sectionsSpace: 3,
                      sections: slices.map((slice) {
                        final color = Color(slice.macroCategory.colorValue);
                        return PieChartSectionData(
                          color: color,
                          value: slice.totalCents.toDouble(),
                          radius: 40,
                          title: slice.percentage >= 8
                              ? '${slice.percentage.round()}%'
                              : '',
                          titleStyle: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 11.5,
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'Total',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppTheme.textMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        Money.formatCompact(viewModel.monthExpenseCents),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                          fontFeatures: AppTheme.tabularNumbers,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            for (final slice in slices) ...<Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Color(
                          slice.macroCategory.colorValue,
                        ).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Icon(
                        CategoryIcons.fromCodePoint(
                          slice.macroCategory.iconCodePoint,
                        ),
                        size: 13,
                        color: Color(slice.macroCategory.colorValue),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        slice.macroCategory.name,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${slice.percentage.toStringAsFixed(1)}%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppTheme.textSecondary,
                        fontFeatures: AppTheme.tabularNumbers,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      Money.format(slice.totalCents),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                        fontFeatures: AppTheme.tabularNumbers,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _AccountsSummaryCard extends StatelessWidget {
  const _AccountsSummaryCard({required this.viewModel});

  final DashboardViewModel viewModel;

  static IconData _iconForAccount(AccountType type) => switch (type) {
    AccountType.bank => Icons.account_balance_outlined,
    AccountType.creditCard => Icons.credit_card_outlined,
    AccountType.cash => Icons.payments_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = viewModel.accountBalances;

    return Container(
      key: const ValueKey<String>('accounts_summary_card'),
      decoration: AppTheme.cardDecoration(radius: 16),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.brandPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.account_balance_outlined,
                  color: AppTheme.brandPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Saldos por cuenta',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Incluye transferencias entre cuentas (ej. abonos a Tarjeta de Crédito).',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++) ...<Widget>[
            _buildAccountRow(theme, items[i]),
            if (i < items.length - 1) const Divider(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildAccountRow(ThemeData theme, AccountBalanceSummary item) {
    final realColor = item.realBalanceTodayCents < 0
        ? AppTheme.expense
        : AppTheme.income;
    final projColor = item.projectedEndOfMonthCents < 0
        ? AppTheme.expense
        : AppTheme.textSecondary;

    return Row(
      children: <Widget>[
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppTheme.surfaceSubtle,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          child: Icon(
            _iconForAccount(item.account.type),
            size: 18,
            color: AppTheme.brandPrimary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                item.account.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                item.account.type.labelEs,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppTheme.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                'Real hoy: ${Money.format(item.realBalanceTodayCents)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: realColor,
                  fontFeatures: AppTheme.tabularNumbers,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'Fin de mes: ${Money.format(item.projectedEndOfMonthCents)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: projColor,
                  fontFeatures: AppTheme.tabularNumbers,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChartLegendDot extends StatelessWidget {
  const _ChartLegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Plan fijado contra lo realizado en las semanas ya iniciadas del mes: por
/// Macro-categoría y con los conceptos que más se desvían.
class _PlanVsActualCard extends ConsumerWidget {
  const _PlanVsActualCard();

  static Color _differenceColor(int cents, bool favorable) {
    if (cents == 0) return AppTheme.textMuted;
    return favorable ? AppTheme.income : AppTheme.expense;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final data = ref.watch(planVsActualProvider).valueOrNull;
    if (data == null) return const SizedBox.shrink();
    final plan = data.plan;

    final String subtitle;
    if (plan == null) {
      subtitle =
          'Este mes no tiene plan fijado. Fíjalo en la matriz con '
          '"Ver: Plan".';
    } else if (data.startedWeekCount == 0) {
      subtitle =
          'Plan fijado el ${WeekCalculator.formatShortDate(plan.capturedOn)}. '
          'El mes aún no empieza.';
    } else {
      subtitle =
          'Plan fijado el ${WeekCalculator.formatShortDate(plan.capturedOn)} · '
          'Compara ${data.startedWeekCount} de ${data.weekCount} semanas '
          '(las ya iniciadas).';
    }

    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: AppTheme.textMuted,
      fontWeight: FontWeight.w700,
    );
    final amountStyle = theme.textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: AppTheme.tabularNumbers,
    );

    Widget amountCell(String text, {TextStyle? style}) => Expanded(
      flex: 3,
      child: Text(
        text,
        textAlign: TextAlign.right,
        style: style ?? amountStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return Container(
      key: const ValueKey<String>('plan_vs_actual_card'),
      decoration: AppTheme.cardDecoration(radius: 16),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.brandPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.compare_arrows_rounded,
                  color: AppTheme.brandPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Plan vs real',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          if (plan != null && data.startedWeekCount > 0) ...<Widget>[
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  flex: 5,
                  child: Text('Macro-categoría', style: labelStyle),
                ),
                amountCell('Plan', style: labelStyle),
                amountCell('Real', style: labelStyle),
                amountCell('Diferencia', style: labelStyle),
              ],
            ),
            const SizedBox(height: 6),
            if (data.macroRows.isEmpty)
              Text(
                'Sin movimientos planeados ni realizados.',
                style: theme.textTheme.bodySmall,
              ),
            for (final row in data.macroRows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      flex: 5,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            CategoryIcons.fromCodePoint(
                              row.macroCategory.iconCodePoint,
                            ),
                            size: 15,
                            color: Color(row.macroCategory.colorValue),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              row.macroCategory.name,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    amountCell(Money.format(row.planToDateCents)),
                    amountCell(Money.format(row.actualToDateCents)),
                    amountCell(
                      Money.format(row.differenceCents, showPlusSign: true),
                      style: amountStyle?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: _differenceColor(
                          row.differenceCents,
                          row.isFavorable,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Text(
              'Mayores desviaciones',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            if (data.topDeviations.isEmpty)
              Text(
                'Sin desviaciones en lo que va del mes.',
                style: theme.textTheme.bodySmall,
              ),
            for (final item in data.topDeviations)
              Padding(
                key: ValueKey<String>('deviation_${item.concept.id}'),
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: <Widget>[
                    Icon(
                      item.differenceCents > 0
                          ? Icons.arrow_upward_rounded
                          : Icons.arrow_downward_rounded,
                      size: 15,
                      color: _differenceColor(
                        item.differenceCents,
                        item.isFavorable,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            item.concept.name,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${item.macroCategory.name} · Plan '
                            '${Money.format(item.planToDateCents)} · Real '
                            '${Money.format(item.actualToDateCents)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: AppTheme.textMuted,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      Money.format(item.differenceCents, showPlusSign: true),
                      style: amountStyle?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: _differenceColor(
                          item.differenceCents,
                          item.isFavorable,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
