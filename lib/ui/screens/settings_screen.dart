import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../models/account_model.dart';
import '../../models/app_settings_model.dart';
import '../../providers/cashflow_providers.dart';
import '../../repositories/cash_flow_repository.dart';
import '../../services/backup_file_helper.dart';
import '../../services/backup_service.dart';

/// Pantalla de configuración (Fase 2):
/// - Fecha de inicio de la proyección (normalizada a lunes).
/// - Umbral mínimo de alerta para Saldo Final.
/// - Saldos iniciales y gestión de cuentas (incluyendo deuda en negativo para TC).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _AccountDraft {
  _AccountDraft({
    required this.id,
    required this.name,
    required this.type,
    required this.isArchived,
    required int initialBalanceCents,
  }) : balanceController = TextEditingController(
         text: Money.formatForInput(initialBalanceCents),
       );

  final String id;
  String name;
  AccountType type;
  final bool isArchived;
  final TextEditingController balanceController;

  void dispose() {
    balanceController.dispose();
  }
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _uuid = Uuid();

  final _formKey = GlobalKey<FormState>();
  final _thresholdController = TextEditingController();

  DateTime? _selectedStartDate;
  DateTime? _normalizedFromDate;
  final List<_AccountDraft> _accountDrafts = <_AccountDraft>[];
  bool _initialized = false;
  bool _saving = false;

  @override
  void dispose() {
    _thresholdController.dispose();
    for (final draft in _accountDrafts) {
      draft.dispose();
    }
    super.dispose();
  }

  void _initFromSnapshot(CashFlowSnapshot snapshot) {
    final oldDrafts = List<_AccountDraft>.from(_accountDrafts);
    _accountDrafts.clear();
    if (oldDrafts.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final draft in oldDrafts) {
          draft.dispose();
        }
      });
    }

    _selectedStartDate = WeekCalculator.startOfMonthBoundedWeek(
      snapshot.settings.startDate,
    );
    _normalizedFromDate = null;
    _thresholdController.text = Money.formatForInput(
      snapshot.settings.lowBalanceThresholdCents,
    );

    for (final account in snapshot.accounts.where((a) => !a.isArchived)) {
      _accountDrafts.add(
        _AccountDraft(
          id: account.id,
          name: account.name,
          type: account.type,
          isArchived: account.isArchived,
          initialBalanceCents: account.initialBalanceCents,
        ),
      );
    }

    _initialized = true;
  }

  int _computePreviewGlobalBalanceCents(List<AccountModel> archivedAccounts) {
    var total = 0;
    for (final archived in archivedAccounts) {
      total += archived.initialBalanceCents;
    }
    for (final draft in _accountDrafts) {
      final parsed = Money.tryParseToCents(draft.balanceController.text);
      if (parsed != null) {
        total += parsed;
      }
    }
    return total;
  }

  Future<void> _pickStartDate() async {
    final currentStart =
        _selectedStartDate ??
        WeekCalculator.startOfMonthBoundedWeek(ref.read(todayProvider));
    final picked = await showDatePicker(
      context: context,
      initialDate: currentStart,
      firstDate: DateTime(2000, 1, 1),
      lastDate: DateTime(2100, 12, 31),
      locale: const Locale('es', 'CO'),
      helpText: 'Selecciona la fecha de inicio',
    );
    if (picked == null) return;

    final normalized = WeekCalculator.startOfMonthBoundedWeek(picked);
    setState(() {
      _selectedStartDate = normalized;
      _normalizedFromDate = WeekCalculator.isSameDay(picked, normalized)
          ? null
          : WeekCalculator.dateOnly(picked);
    });
  }

  Future<void> _showAccountDialog({_AccountDraft? existing}) async {
    final result = await showDialog<_AccountDialogResult>(
      context: context,
      builder: (ctx) => _AccountEditorDialog(
        initialName: existing?.name ?? '',
        initialType: existing?.type ?? AccountType.bank,
        showBalanceField: existing == null,
      ),
    );

    if (result == null || !mounted) return;

    setState(() {
      if (existing != null) {
        existing.name = result.name;
        existing.type = result.type;
      } else {
        _accountDrafts.add(
          _AccountDraft(
            id: 'acc_${_uuid.v4()}',
            name: result.name,
            type: result.type,
            isArchived: false,
            initialBalanceCents: result.initialBalanceCents ?? 0,
          ),
        );
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final startDate = _selectedStartDate;
    if (startDate == null) return;

    final thresholdCents = Money.tryParseToCents(
      _thresholdController.text,
    );
    if (thresholdCents == null) return;

    final updatedAccounts = <AccountModel>[];
    for (final draft in _accountDrafts) {
      final cents = Money.tryParseToCents(draft.balanceController.text);
      if (cents == null) return;
      updatedAccounts.add(
        AccountModel(
          id: draft.id,
          name: draft.name,
          type: draft.type,
          initialBalanceCents: cents,
          isArchived: draft.isArchived,
        ),
      );
    }

    setState(() => _saving = true);
    try {
      final newSettings = AppSettingsModel(
        startDate: startDate,
        lowBalanceThresholdCents: thresholdCents,
      );
      await ref
          .read(cashFlowDataProvider.notifier)
          .saveSettingsAndAccounts(
            settings: newSettings,
            updatedAccounts: updatedAccounts,
          );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configuración guardada correctamente'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al guardar configuración: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _confirmResetDemoData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurar datos de ejemplo'),
        content: const Text(
          'Esta acción reemplazará tu configuración, cuentas y movimientos '
          'guardados localmente por los datos de ejemplo iniciales. ¿Deseas continuar?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Restaurar'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      await ref.read(cashFlowDataProvider.notifier).resetToDemoData();
      final freshSnapshot = ref.read(cashFlowDataProvider).valueOrNull;
      if (freshSnapshot != null && mounted) {
        setState(() {
          _initFromSnapshot(freshSnapshot);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Datos de ejemplo restaurados'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al restaurar ejemplo: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _confirmClearAllMovements() async {
    final result = await showDialog<_ClearMovementsResult>(
      context: context,
      builder: (ctx) => const _ClearMovementsDialog(),
    );

    if (result == null || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(cashFlowDataProvider.notifier)
          .clearAllMovements(
            resetAccountBalancesToZero: result.resetBalancesToZero,
          );
      final freshSnapshot = ref.read(cashFlowDataProvider).valueOrNull;
      if (freshSnapshot != null && mounted) {
        setState(() {
          _initFromSnapshot(freshSnapshot);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Movimientos y recurrencias eliminados. ¡Listo para empezar desde cero!',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al limpiar movimientos: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _handleExportBackup() async {
    if (_saving) return;
    final snapshot = ref.read(cashFlowDataProvider).valueOrNull;
    if (snapshot == null) return;

    setState(() => _saving = true);
    final fileName = BackupService.suggestedFileName();
    final jsonContent = BackupService.encodeSnapshot(snapshot);
    BackupExportResult exportResult;
    try {
      exportResult = await BackupFileHelper.exportJsonFile(
        fileName: fileName,
        jsonContent: jsonContent,
      );
    } catch (_) {
      exportResult = BackupExportResult(
        fileName: fileName,
        downloadedInBrowser: false,
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _ExportBackupDialog(
        snapshot: snapshot,
        jsonContent: jsonContent,
        exportResult: exportResult,
      ),
    );
  }

  Future<void> _handleImportBackup() async {
    final parsed = await showDialog<ParsedBackup>(
      context: context,
      builder: (ctx) => const _ImportBackupDialog(),
    );
    if (parsed == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ConfirmImportBackupDialog(parsed: parsed),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(cashFlowDataProvider.notifier)
          .importSnapshot(parsed.snapshot);
      if (!mounted) return;
      setState(() {
        _initFromSnapshot(parsed.snapshot);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Respaldo importado y guardado correctamente'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al importar respaldo: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  static IconData _iconForAccountType(AccountType type) => switch (type) {
    AccountType.bank => Icons.account_balance_outlined,
    AccountType.creditCard => Icons.credit_card_outlined,
    AccountType.cash => Icons.payments_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final snapshotAsync = ref.watch(cashFlowDataProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: const Text(
          'Configuración',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: snapshotAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Error cargando configuración: $err',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ),
        data: (snapshot) {
          if (!_initialized) {
            _initFromSnapshot(snapshot);
          }

          final startDate = _selectedStartDate!;
          final archivedAccounts = snapshot.accounts
              .where((a) => a.isArchived)
              .toList();
          final globalInitialPreviewCents = _computePreviewGlobalBalanceCents(
            archivedAccounts,
          );

          final excludedManualCount = snapshot.transactions
              .where(
                (tx) => WeekCalculator.compareDates(tx.date, startDate) < 0,
              )
              .length;

          return Column(
            children: <Widget>[
              Expanded(
                child: Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _buildStartDateCard(
                              theme: theme,
                              startDate: startDate,
                              excludedManualCount: excludedManualCount,
                            ),
                            const SizedBox(height: 16),
                            _buildThresholdCard(theme),
                            const SizedBox(height: 16),
                            _buildAccountsCard(
                              theme: theme,
                              globalInitialPreviewCents:
                                  globalInitialPreviewCents,
                            ),
                            const SizedBox(height: 16),
                            _buildMaintenanceCard(theme),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _buildBottomSaveBar(
                theme: theme,
                globalInitialPreviewCents: globalInitialPreviewCents,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStartDateCard({
    required ThemeData theme,
    required DateTime startDate,
    required int excludedManualCount,
  }) {
    final weekEnd = WeekCalculator.endOfMonthBoundedWeek(startDate);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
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
                  Icons.calendar_month_outlined,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Fecha de inicio de proyección',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Los saldos iniciales corresponden al comienzo de esta semana '
              '(siempre lunes a domingo). No se admiten movimientos anteriores.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            InkWell(
              key: const ValueKey<String>('settings_start_date_picker'),
              onTap: _saving ? null : _pickStartDate,
              borderRadius: BorderRadius.circular(10),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Inicio de semana',
                  border: OutlineInputBorder(),
                  suffixIcon: Icon(Icons.edit_calendar_outlined),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      WeekCalculator.formatShortDate(startDate),
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Semana: ${WeekCalculator.formatDayMonth(startDate)} – '
                      '${WeekCalculator.formatShortDate(weekEnd)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_normalizedFromDate != null) ...<Widget>[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Elegiste ${WeekCalculator.formatShortDate(_normalizedFromDate!)}; '
                        'se ajustó al inicio de esa semana (${WeekCalculator.formatShortDate(startDate)}).',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (excludedManualCount > 0) ...<Widget>[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4E5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFFFB74D).withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: Color(0xFFE65100),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Hay $excludedManualCount movimiento(s) con fecha anterior '
                        'a este lunes; quedarán fuera del cálculo.',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: const Color(0xFF7A3800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildThresholdCard(ThemeData theme) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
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
                  Icons.warning_amber_outlined,
                  color: Color(0xFFB71C1C),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Umbral mínimo de alerta',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Las semanas cuyo Saldo Final caiga por debajo de este valor '
              'se resaltarán en rojo suave como alerta.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const ValueKey<String>('settings_threshold_field'),
              controller: _thresholdController,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Umbral mínimo (CAD)',
                prefixText: r'CA$ ',
                hintText: '0',
                helperText: 'Por defecto 0 (alerta solo con saldo negativo)',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                final parsed = Money.tryParseToCents(value ?? '');
                if (parsed == null) {
                  return 'Ingresa un monto numérico válido en CAD';
                }
                return null;
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountsCard({
    required ThemeData theme,
    required int globalInitialPreviewCents,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Saldos iniciales por cuenta',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey<String>('settings_add_account_button'),
                  onPressed: _saving ? null : () => _showAccountDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Agregar cuenta'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'El saldo global inicial es la suma de todas las cuentas. '
              'Para Tarjeta de Crédito registra la deuda en negativo (ej. -950).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < _accountDrafts.length; i++) ...<Widget>[
              _buildAccountRow(theme, _accountDrafts[i]),
              if (i < _accountDrafts.length - 1) const SizedBox(height: 12),
            ],
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  'Saldo inicial global',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  Money.format(globalInitialPreviewCents),
                  key: const ValueKey<String>('settings_global_balance_preview'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: AppTheme.tabularNumbers,
                    color: globalInitialPreviewCents < 0
                        ? AppTheme.expense
                        : AppTheme.income,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountRow(ThemeData theme, _AccountDraft draft) {
    final isCreditCard = draft.type == AccountType.creditCard;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                _iconForAccountType(draft.type),
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      draft.name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (draft.name.trim().toLowerCase() !=
                        draft.type.labelEs.toLowerCase())
                      Text(
                        draft.type.labelEs,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _saving
                    ? null
                    : () => _showAccountDialog(existing: draft),
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Editar cuenta',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            key: ValueKey<String>('account_balance_${draft.id}'),
            controller: draft.balanceController,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Saldo inicial (CAD)',
              prefixText: r'CA$ ',
              isDense: true,
              border: const OutlineInputBorder(),
              helperText: isCreditCard
                  ? 'Usa valor negativo para deuda inicial (ej. -950.00)'
                  : null,
            ),
            validator: (value) {
              final parsed = Money.tryParseToCents(value ?? '');
              if (parsed == null) {
                return 'Ingresa un saldo numérico válido';
              }
              return null;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMaintenanceCard(ThemeData theme) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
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
                  Icons.backup_outlined,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Respaldo y restauración (JSON)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Exporta una copia completa en JSON (schemaVersion v${BackupService.currentSchemaVersion}) '
              'o importa un respaldo previo con confirmación antes de sobrescribir tus datos.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                FilledButton.tonalIcon(
                  key: const ValueKey<String>('settings_export_backup_button'),
                  onPressed: _saving ? null : _handleExportBackup,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('Exportar respaldo'),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey<String>('settings_import_backup_button'),
                  onPressed: _saving ? null : _handleImportBackup,
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Importar respaldo'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('settings_reset_demo_button'),
                  onPressed: _saving ? null : _confirmResetDemoData,
                  icon: const Icon(Icons.restore, size: 18),
                  label: const Text('Restaurar ejemplo'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('settings_clear_movements_button'),
                  onPressed: _saving ? null : _confirmClearAllMovements,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.expense,
                    side: BorderSide(
                      color: AppTheme.expense.withValues(alpha: 0.45),
                    ),
                  ),
                  icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                  label: const Text('Limpiar movimientos (empezar en cero)'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSaveBar({
    required ThemeData theme,
    required int globalInitialPreviewCents,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'Saldo inicial global',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      Money.format(globalInitialPreviewCents),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: AppTheme.tabularNumbers,
                        color: globalInitialPreviewCents < 0
                            ? AppTheme.expense
                            : AppTheme.income,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                key: const ValueKey<String>('settings_save_button'),
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: const Text('Guardar cambios'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClearMovementsResult {
  const _ClearMovementsResult({required this.resetBalancesToZero});

  final bool resetBalancesToZero;
}

class _ClearMovementsDialog extends StatefulWidget {
  const _ClearMovementsDialog();

  @override
  State<_ClearMovementsDialog> createState() => _ClearMovementsDialogState();
}

class _ClearMovementsDialogState extends State<_ClearMovementsDialog> {
  bool _resetBalancesToZero = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Limpiar todos los movimientos'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Se eliminarán todos los movimientos manuales, reglas recurrentes '
              'y excepciones (incluyendo los de conceptos archivados o datos '
              'anteriores de ejemplo).',
            ),
            const SizedBox(height: 8),
            Text(
              'Tus cuentas y tu estructura de 4 niveles (Macro-categorías, '
              'Categorías, Subcategorías y Conceptos) se conservarán intactas.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              key: const ValueKey<String>('clear_movements_reset_balances'),
              contentPadding: EdgeInsets.zero,
              value: _resetBalancesToZero,
              onChanged: (v) =>
                  setState(() => _resetBalancesToZero = v ?? false),
              title: const Text(
                'También poner saldos iniciales de cuentas en CA\$0',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey<String>('confirm_clear_movements_button'),
          onPressed: () => Navigator.of(context).pop(
            _ClearMovementsResult(resetBalancesToZero: _resetBalancesToZero),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.expense,
            foregroundColor: Colors.white,
          ),
          child: const Text('Limpiar todo'),
        ),
      ],
    );
  }
}

class _AccountDialogResult {
  const _AccountDialogResult({
    required this.name,
    required this.type,
    this.initialBalanceCents,
  });

  final String name;
  final AccountType type;
  final int? initialBalanceCents;
}

class _AccountEditorDialog extends StatefulWidget {
  const _AccountEditorDialog({
    required this.initialName,
    required this.initialType,
    required this.showBalanceField,
  });

  final String initialName;
  final AccountType initialType;
  final bool showBalanceField;

  @override
  State<_AccountEditorDialog> createState() => _AccountEditorDialogState();
}

class _AccountEditorDialogState extends State<_AccountEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  late AccountType _selectedType;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _balanceController = TextEditingController(text: '0');
    _selectedType = widget.initialType;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final balanceCents = widget.showBalanceField
        ? (Money.tryParseToCents(_balanceController.text) ?? 0)
        : null;
    Navigator.of(context).pop(
      _AccountDialogResult(
        name: _nameController.text.trim(),
        type: _selectedType,
        initialBalanceCents: balanceCents,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.showBalanceField;
    return AlertDialog(
      title: Text(isNew ? 'Nueva cuenta' : 'Editar cuenta'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextFormField(
                key: const ValueKey<String>('account_dialog_name'),
                controller: _nameController,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre de la cuenta',
                  hintText: 'Ej. Nequi, Cuenta Ahorros, Visa',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Ingresa un nombre para la cuenta';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<AccountType>(
                key: const ValueKey<String>('account_dialog_type'),
                value: _selectedType,
                decoration: const InputDecoration(
                  labelText: 'Tipo de cuenta',
                  border: OutlineInputBorder(),
                ),
                items: AccountType.values
                    .map(
                      (type) => DropdownMenuItem<AccountType>(
                        value: type,
                        child: Row(
                          children: <Widget>[
                            Icon(
                              _SettingsScreenState._iconForAccountType(type),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(type.labelEs),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedType = value);
                  }
                },
              ),
              if (isNew) ...<Widget>[
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey<String>('account_dialog_balance'),
                  controller: _balanceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Saldo inicial (CAD)',
                    prefixText: r'CA$ ',
                    border: const OutlineInputBorder(),
                    helperText: _selectedType == AccountType.creditCard
                        ? 'Para deuda usa negativo (ej. -950.00)'
                        : 'Saldo al inicio de la semana de arranque',
                  ),
                  validator: (value) {
                    final parsed = Money.tryParseToCents(value ?? '');
                    if (parsed == null) {
                      return 'Ingresa un valor numérico válido';
                    }
                    return null;
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey<String>('account_dialog_confirm'),
          onPressed: _submit,
          child: Text(isNew ? 'Agregar' : 'Aplicar'),
        ),
      ],
    );
  }
}

class _ExportBackupDialog extends StatelessWidget {
  const _ExportBackupDialog({
    required this.snapshot,
    required this.jsonContent,
    required this.exportResult,
  });

  final CashFlowSnapshot snapshot;
  final String jsonContent;
  final BackupExportResult exportResult;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String statusMessage;
    if (exportResult.downloadedInBrowser) {
      statusMessage = 'Se descargó "${exportResult.fileName}" en tu navegador.';
    } else if (exportResult.savedFilePath != null) {
      statusMessage = 'Archivo guardado en:\n${exportResult.savedFilePath}';
    } else {
      statusMessage =
          'Respaldo "${exportResult.fileName}" listo para copiar al portapapeles.';
    }

    return AlertDialog(
      title: const Text('Respaldo JSON exportado'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Icon(
                      Icons.check_circle_outline,
                      size: 18,
                      color: Color(0xFF1B8A5A),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusMessage,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: const Color(0xFF1B5E20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Esquema v${BackupService.currentSchemaVersion} · '
                '${snapshot.accounts.length} cuentas · '
                '${snapshot.macroCategories.length} macro-cat. · '
                '${snapshot.categories.length} cat. · '
                '${snapshot.subcategories.length} subcat. · '
                '${snapshot.concepts.length} conceptos · '
                '${snapshot.transactions.length} mov. · '
                '${snapshot.recurringRules.length} recurrencias',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                height: 180,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    jsonContent,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
        FilledButton.icon(
          key: const ValueKey<String>('copy_backup_json_button'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: jsonContent));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('JSON copiado al portapapeles'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          },
          icon: const Icon(Icons.copy_outlined, size: 16),
          label: const Text('Copiar JSON'),
        ),
      ],
    );
  }
}

class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog();

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  final _jsonController = TextEditingController();
  String? _errorMessage;
  List<SavedBackupFileEntry> _savedFiles = const <SavedBackupFileEntry>[];

  @override
  void initState() {
    super.initState();
    _loadSavedFiles();
  }

  Future<void> _loadSavedFiles() async {
    try {
      final files = await BackupFileHelper.listSavedBackupFiles();
      if (!mounted) return;
      setState(() => _savedFiles = files);
    } catch (_) {
      // Si falla la lectura del directorio local, continuar sin bloquear el diálogo.
    }
  }

  @override
  void dispose() {
    _jsonController.dispose();
    super.dispose();
  }

  Future<void> _pickBrowserFile() async {
    try {
      final content = await BackupFileHelper.pickJsonFileContent();
      if (content == null || !mounted) return;
      setState(() {
        _jsonController.text = content;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'No se pudo leer el archivo: $e');
    }
  }

  Future<void> _loadSavedFile(SavedBackupFileEntry entry) async {
    try {
      final content = await BackupFileHelper.readFileFromPath(entry.path);
      if (!mounted) return;
      setState(() {
        _jsonController.text = content;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'No se pudo leer el archivo: $e');
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;
    setState(() {
      _jsonController.text = text;
      _errorMessage = null;
    });
  }

  void _validateAndContinue() {
    try {
      final parsed = BackupService.parseBackupJson(_jsonController.text);
      Navigator.of(context).pop(parsed);
    } on BackupFormatException catch (e) {
      setState(() => _errorMessage = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Importar respaldo JSON'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Carga un archivo .json o pega el contenido de un respaldo exportado. '
                'Antes de aplicar cambios verás un resumen para confirmar.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (BackupFileHelper.supportsBrowserFilePicker)
                    FilledButton.tonalIcon(
                      onPressed: _pickBrowserFile,
                      icon: const Icon(Icons.folder_open_outlined, size: 18),
                      label: const Text('Seleccionar archivo .json'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste_outlined, size: 18),
                    label: const Text('Pegar del portapapeles'),
                  ),
                ],
              ),
              if (_savedFiles.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  'Respaldos guardados localmente:',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _savedFiles.take(5).map((entry) {
                    return ActionChip(
                      avatar: const Icon(Icons.description_outlined, size: 16),
                      label: Text(entry.name),
                      onPressed: () => _loadSavedFile(entry),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey<String>('import_backup_json_field'),
                controller: _jsonController,
                maxLines: 8,
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Contenido JSON del respaldo',
                  hintText: '{ "app": "app_flujocaja", "schemaVersion": 3, ... }',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDECEC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFB71C1C).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: const Color(0xFFB71C1C),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          key: const ValueKey<String>('validate_import_backup_button'),
          onPressed: _validateAndContinue,
          icon: const Icon(Icons.verified_outlined, size: 18),
          label: const Text('Validar respaldo'),
        ),
      ],
    );
  }
}

class _ConfirmImportBackupDialog extends StatelessWidget {
  const _ConfirmImportBackupDialog({required this.parsed});

  final ParsedBackup parsed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snap = parsed.snapshot;
    return AlertDialog(
      title: const Text('Confirmar importación de respaldo'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4E5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFFFB74D).withValues(alpha: 0.7),
                  ),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Color(0xFFE65100),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Esta acción reemplazará todos los datos actuales guardados localmente en este dispositivo.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF7A3800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _SummaryRow(
                label: 'Versión de esquema',
                value: parsed.migratedFromLegacySchema
                    ? 'v${parsed.schemaVersion} (migrado a 4 niveles)'
                    : 'v${parsed.schemaVersion}',
              ),
              _SummaryRow(
                label: 'Fecha de inicio',
                value: WeekCalculator.formatShortDate(snap.settings.startDate),
              ),
              _SummaryRow(
                label: 'Umbral de alerta',
                value: Money.format(snap.settings.lowBalanceThresholdCents),
              ),
              const Divider(height: 16),
              _SummaryRow(label: 'Cuentas', value: '${snap.accounts.length}'),
              _SummaryRow(
                label: 'Macro-categorías',
                value: '${snap.macroCategories.length}',
              ),
              _SummaryRow(
                label: 'Categorías',
                value: '${snap.categories.length}',
              ),
              _SummaryRow(
                label: 'Subcategorías',
                value: '${snap.subcategories.length}',
              ),
              _SummaryRow(
                label: 'Conceptos',
                value: '${snap.concepts.length}',
              ),
              _SummaryRow(
                label: 'Movimientos manuales',
                value: '${snap.transactions.length}',
              ),
              _SummaryRow(
                label: 'Reglas recurrentes',
                value: '${snap.recurringRules.length}',
              ),
              _SummaryRow(
                label: 'Excepciones de recurrencia',
                value: '${snap.recurrenceExceptions.length}',
              ),
              if (parsed.exportedAt != null) ...<Widget>[
                const Divider(height: 16),
                Text(
                  'Exportado: ${WeekCalculator.formatShortDate(parsed.exportedAt!.toLocal())}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          key: const ValueKey<String>('confirm_import_backup_button'),
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.check, size: 18),
          label: const Text('Confirmar e importar'),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
