import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/category_icons.dart';
import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../models/account_model.dart';
import '../../models/concept_model.dart';
import '../../models/transaction_model.dart';
import '../../providers/cashflow_providers.dart';
import '../../providers/dashboard_providers.dart';

/// Pantalla de Dashboard (Fase 4):
/// - KPIs financieros y saldos por cuenta.
/// - Gráficos con `fl_chart`: evolución de saldo semanal, ingresos vs gastos
///   y distribución de gastos por Macro-categoría.
/// - Alertas accionables: proyectados vencidos (confirmar en 1 toque),
///   semanas bajo umbral mínimo y presupuestos semanales/mensuales.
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
        title: const Text(
          'Dashboard',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: <Widget>[
          if (!isCurrentMonth)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: () =>
                    ref.read(selectedMatrixMonthProvider.notifier).goToToday(),
                icon: const Icon(Icons.today, size: 18),
                label: const Text('Hoy'),
              ),
            ),
        ],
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
            const Divider(height: 1),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 900;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _KpiGrid(viewModel: vm),
                            const SizedBox(height: 16),

                            // Centro de alertas accionables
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
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                            ),
                            const SizedBox(height: 16),

                            // Gráfica de evolución de Saldo Final semanal
                            _BalanceTrendChartCard(viewModel: vm),
                            const SizedBox(height: 16),

                            // Gráficos de Barras + Dona (lado a lado en escritorio)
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
                                  const SizedBox(width: 16),
                                  Expanded(
                                    flex: 5,
                                    child: _ExpenseMacroPieCard(viewModel: vm),
                                  ),
                                ],
                              )
                            else ...<Widget>[
                              _IncomeExpenseBarChartCard(viewModel: vm),
                              const SizedBox(height: 16),
                              _ExpenseMacroPieCard(viewModel: vm),
                            ],
                            const SizedBox(height: 16),

                            // Desglose por cuenta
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
      color: theme.colorScheme.surface,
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton.filledTonal(
                    onPressed: onPrevious,
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Mes anterior',
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 150),
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton.filledTonal(
                    onPressed: onNext,
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Mes siguiente',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: criticalAlertCount > 0
                      ? const Color(0xFFFFF3E0)
                      : const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      criticalAlertCount > 0
                          ? Icons.notifications_active_outlined
                          : Icons.check_circle_outline,
                      size: 16,
                      color: criticalAlertCount > 0
                          ? const Color(0xFFE65100)
                          : const Color(0xFF1B8A5A),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      criticalAlertCount > 0
                          ? '$criticalAlertCount alerta(s) activa(s)'
                          : 'Sin alertas críticas',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: criticalAlertCount > 0
                            ? const Color(0xFFE65100)
                            : const Color(0xFF1B8A5A),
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
    final theme = Theme.of(context);
    final threshold = viewModel.settings.lowBalanceThresholdCents;
    final cards = <Widget>[
      _KpiCard(
        key: const ValueKey<String>('kpi_real_today'),
        label: 'Saldo Real Hoy',
        value: Money.format(viewModel.realBalanceTodayCents),
        subtitle: 'Solo movimientos realizados',
        icon: Icons.account_balance_wallet_outlined,
        accentColor: viewModel.realBalanceTodayCents < 0
            ? const Color(0xFFB71C1C)
            : const Color(0xFF1B8A5A),
      ),
      _KpiCard(
        key: const ValueKey<String>('kpi_projected_eom'),
        label: 'Proyectado Fin de Mes',
        value: Money.format(viewModel.projectedEndOfMonthCents),
        subtitle: viewModel.projectedEndOfMonthCents < threshold
            ? 'Por debajo del umbral (${Money.format(threshold)})'
            : 'Cierre de ${viewModel.month.title}',
        icon: Icons.trending_up,
        accentColor: viewModel.projectedEndOfMonthCents < threshold
            ? const Color(0xFFB71C1C)
            : theme.colorScheme.primary,
      ),
      _KpiCard(
        key: const ValueKey<String>('kpi_month_income'),
        label: 'Ingresos del Mes',
        value: Money.format(viewModel.monthIncomeCents),
        subtitle: '${viewModel.monthWeeklyBars.length} semanas del mes',
        icon: Icons.arrow_downward,
        accentColor: const Color(0xFF1B8A5A),
      ),
      _KpiCard(
        key: const ValueKey<String>('kpi_month_expense'),
        label: 'Gastos del Mes',
        value: Money.format(viewModel.monthExpenseCents),
        subtitle:
            'Flujo neto: ${Money.format(viewModel.monthNetFlowCents, showPlusSign: true)}',
        icon: Icons.arrow_upward,
        accentColor: const Color(0xFFC62828),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 840 ? 4 : 2;
        const spacing = 12.0;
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
  });

  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 16, color: accentColor),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: accentColor,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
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
      return Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: const Color(0xFFE8F5E9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: const Color(0xFF1B8A5A).withValues(alpha: 0.35),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.verified_outlined,
                color: Color(0xFF1B8A5A),
                size: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Todo bajo control',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1B5E20),
                      ),
                    ),
                    Text(
                      'No tienes proyectados vencidos, semanas bajo el umbral ni presupuestos excedidos en este período.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF2E7D32),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
          const SizedBox(height: 12),
        ],
        if (viewModel.lowBalanceAlerts.isNotEmpty) ...<Widget>[
          _LowBalanceAlertsCard(
            alerts: viewModel.lowBalanceAlerts,
            thresholdCents: viewModel.settings.lowBalanceThresholdCents,
          ),
          const SizedBox(height: 12),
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
    return Card(
      key: const ValueKey<String>('overdue_projected_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: const Color(0xFFE65100).withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.schedule,
                  color: Color(0xFFE65100),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Proyectados vencidos (${items.length})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFBF360C),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Movimientos proyectados con fecha anterior a hoy pendientes de confirmar como realizados.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < items.length; i++) ...<Widget>[
              _buildRow(context, theme, items[i]),
              if (i < items.length - 1) const Divider(height: 14),
            ],
          ],
        ),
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
      TransactionType.income => const Color(0xFF1B8A5A),
      TransactionType.expense => const Color(0xFFC62828),
      TransactionType.transfer => theme.colorScheme.secondary,
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                tx.description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${WeekCalculator.formatShortDate(tx.date)} '
                '(hace ${item.daysOverdue} día${item.daysOverdue == 1 ? '' : 's'}) · '
                '${item.hierarchyLabel} · ${item.accountLabel}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          Money.format(tx.amountCents),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: amountColor,
          ),
        ),
        const SizedBox(width: 10),
        FilledButton.tonalIcon(
          key: ValueKey<String>('confirm_overdue_${tx.id}'),
          onPressed: () => onConfirm(tx),
          icon: const Icon(Icons.check, size: 16),
          label: const Text('Confirmar'),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
          ),
        ),
      ],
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
    return Card(
      key: const ValueKey<String>('low_balance_alerts_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: const Color(0xFFFDECEC),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: const Color(0xFFB71C1C).withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.warning_rounded,
                  color: Color(0xFFB71C1C),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Alertas de saldo bajo (${alerts.length} semana${alerts.length == 1 ? '' : 's'})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFB71C1C),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Semanas donde el Saldo Final proyectado cae por debajo de tu umbral mínimo (${Money.format(thresholdCents)}).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: const Color(0xFF7F1D1D),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: alerts.map((alert) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFFB71C1C).withValues(alpha: 0.3),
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
                          color: const Color(0xFF7F1D1D),
                        ),
                      ),
                      Text(
                        'Saldo: ${Money.format(alert.closingBalanceCents)}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFB71C1C),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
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
    return Card(
      key: const ValueKey<String>('budget_alerts_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: const Color(0xFFEF6C00).withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Color(0xFFEF6C00),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    exceededCount > 0
                        ? 'Alertas de presupuesto ($exceededCount excedido${exceededCount == 1 ? '' : 's'})'
                        : 'Seguimiento de presupuestos (${alerts.length} cerca del límite)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFB26A00),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < alerts.length; i++) ...<Widget>[
              _buildBudgetItem(theme, alerts[i]),
              if (i < alerts.length - 1) const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBudgetItem(ThemeData theme, BudgetAlertItem item) {
    final pct = (item.ratio * 100).round();
    final progressValue = item.ratio.clamp(0.0, 1.0);
    final isExceeded = item.isExceeded;
    final barColor = isExceeded
        ? const Color(0xFFEF6C00)
        : const Color(0xFFF9A825);

    final periodLabel = item.period == BudgetPeriod.weekly && item.week != null
        ? 'Semanal (${item.week!.formatHeaderRange()})'
        : 'Mensual';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isExceeded
            ? const Color(0xFFFFF8E1)
            : theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: barColor.withValues(alpha: isExceeded ? 0.5 : 0.3),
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
                      '${item.macroCategory.name} › ${item.subcategory.name} · $periodLabel',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: barColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isExceeded ? 'Excedido ($pct%)' : '$pct% usado',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isExceeded
                        ? const Color(0xFFB26A00)
                        : const Color(0xFF8D6E00),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progressValue,
              minHeight: 7,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                'Ejecutado: ${Money.format(item.spentCents)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Límite: ${Money.format(item.budgetCents)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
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

    return Card(
      key: const ValueKey<String>('balance_trend_chart_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.show_chart,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Evolución del Saldo Final semanal',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  'Umbral: ${Money.format(viewModel.settings.lowBalanceThresholdCents)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: const Color(0xFFB71C1C),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Proyección semanal del mes seleccionado más las próximas 4 semanas (puntos rojos = bajo el umbral).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            if (points.isEmpty)
              const SizedBox(
                height: 180,
                child: Center(
                  child: Text('Sin semanas posteriores a la fecha de inicio'),
                ),
              )
            else
              SizedBox(
                height: 230,
                child: _buildLineChart(theme, points, threshold),
              ),
          ],
        ),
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
    final pad = span == 0 ? 10000000.0 : span * 0.18;
    minY -= pad;
    maxY += pad;

    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].closingBalanceCents.toDouble()),
    ];

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: math.max(0, points.length - 1).toDouble(),
        minY: minY,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: <HorizontalLine>[
            HorizontalLine(
              y: threshold,
              color: const Color(0xFFB71C1C).withValues(alpha: 0.75),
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
              reservedSize: 60,
              getTitlesWidget: (value, meta) {
                if (value == meta.min || value == meta.max) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    Money.formatCompact(value.round()),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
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
                          ? const Color(0xFFB71C1C)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => theme.colorScheme.inverseSurface,
            getTooltipItems: (touchedSpots) => touchedSpots.map((spot) {
              final idx = spot.x.round().clamp(0, points.length - 1);
              final pt = points[idx];
              return LineTooltipItem(
                '${pt.week.formatHeaderRange()}\n${Money.format(pt.closingBalanceCents)}',
                TextStyle(
                  color: theme.colorScheme.onInverseSurface,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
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
            color: theme.colorScheme.primary,
            barWidth: 3,
            belowBarData: BarAreaData(
              show: true,
              color: theme.colorScheme.primary.withValues(alpha: 0.1),
            ),
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, _, _, index) {
                final isBelow = points[index].isBelowThreshold;
                return FlDotCirclePainter(
                  radius: isBelow ? 5.5 : 4,
                  color: isBelow
                      ? const Color(0xFFB71C1C)
                      : theme.colorScheme.primary,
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
    final maxY = maxValue == 0 ? 10000000.0 : maxValue * 1.18;

    return Card(
      key: const ValueKey<String>('income_expense_bar_chart_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.bar_chart_rounded,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ingresos vs Gastos por semana',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Wrap(
              spacing: 14,
              children: <Widget>[
                _ChartLegendDot(color: Color(0xFF1B8A5A), label: 'Ingresos'),
                _ChartLegendDot(color: Color(0xFFC62828), label: 'Gastos'),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  minY: 0,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.45,
                      ),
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
                        reservedSize: 56,
                        getTitlesWidget: (value, meta) {
                          if (value == meta.max) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(
                              Money.formatCompact(value.round()),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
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
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => theme.colorScheme.inverseSurface,
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final pt = bars[groupIndex];
                        final label = rodIndex == 0 ? 'Ingresos' : 'Gastos';
                        final cents = rodIndex == 0
                            ? pt.incomeCents
                            : pt.expenseCents;
                        return BarTooltipItem(
                          '${pt.week.formatHeaderRange()}\n$label: ${Money.format(cents)}',
                          TextStyle(
                            color: theme.colorScheme.onInverseSurface,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        );
                      },
                    ),
                  ),
                  barGroups: <BarChartGroupData>[
                    for (var i = 0; i < bars.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 4,
                        barRods: <BarChartRodData>[
                          BarChartRodData(
                            toY: bars[i].incomeCents.toDouble(),
                            color: const Color(0xFF1B8A5A),
                            width: 14,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                          BarChartRodData(
                            toY: bars[i].expenseCents.toDouble(),
                            color: const Color(0xFFC62828),
                            width: 14,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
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

    return Card(
      key: const ValueKey<String>('expense_macro_pie_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.pie_chart_outline,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Gastos por Macro-categoría',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Distribución de gastos en ${viewModel.month.title}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            if (slices.isEmpty)
              const SizedBox(
                height: 220,
                child: Center(
                  child: Text('Sin gastos registrados en este mes'),
                ),
              )
            else ...<Widget>[
              SizedBox(
                height: 185,
                child: PieChart(
                  PieChartData(
                    centerSpaceRadius: 42,
                    sectionsSpace: 2,
                    sections: slices.map((slice) {
                      final color = Color(slice.macroCategory.colorValue);
                      return PieChartSectionData(
                        color: color,
                        value: slice.totalCents.toDouble(),
                        radius: 46,
                        title: slice.percentage >= 8
                            ? '${slice.percentage.round()}%'
                            : '',
                        titleStyle: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              for (final slice in slices) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Color(slice.macroCategory.colorValue),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        CategoryIcons.fromCodePoint(
                          slice.macroCategory.iconCodePoint,
                        ),
                        size: 15,
                        color: Color(slice.macroCategory.colorValue),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          slice.macroCategory.name,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${slice.percentage.toStringAsFixed(1)}%',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        Money.format(slice.totalCents),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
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

    return Card(
      key: const ValueKey<String>('accounts_summary_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.account_balance_outlined,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'Saldos por cuenta',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Incluye transferencias entre cuentas (ej. pagos a Tarjeta de Crédito).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < items.length; i++) ...<Widget>[
              _buildAccountRow(theme, items[i]),
              if (i < items.length - 1) const Divider(height: 14),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAccountRow(ThemeData theme, AccountBalanceSummary item) {
    final realColor = item.realBalanceTodayCents < 0
        ? const Color(0xFFB71C1C)
        : const Color(0xFF1B8A5A);
    final projColor = item.projectedEndOfMonthCents < 0
        ? const Color(0xFFB71C1C)
        : theme.colorScheme.onSurface;

    return Row(
      children: <Widget>[
        CircleAvatar(
          radius: 17,
          backgroundColor: theme.colorScheme.primaryContainer.withValues(
            alpha: 0.5,
          ),
          foregroundColor: theme.colorScheme.primary,
          child: Icon(_iconForAccount(item.account.type), size: 18),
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
              ),
              Text(
                item.account.type.labelEs,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Text(
              'Real hoy: ${Money.format(item.realBalanceTodayCents)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: realColor,
              ),
            ),
            Text(
              'Fin de mes: ${Money.format(item.projectedEndOfMonthCents)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: projColor,
              ),
            ),
          ],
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
