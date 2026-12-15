import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'providers/cashflow_providers.dart';
import 'repositories/hive_cash_flow_repository.dart';
import 'ui/screens/cashflow_matrix_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_CO', null);
  Intl.defaultLocale = 'es_CO';

  await Hive.initFlutter();
  final repository = await HiveCashFlowRepository.open();

  runApp(
    ProviderScope(
      overrides: <Override>[
        cashFlowRepositoryProvider.overrideWithValue(repository),
      ],
      child: const AppFlujocaja(),
    ),
  );
}

class _MultiplatformScrollBehavior extends MaterialScrollBehavior {
  const _MultiplatformScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class AppFlujocaja extends StatelessWidget {
  const AppFlujocaja({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F5E78),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'Flujo de Caja Semanal',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _MultiplatformScrollBehavior(),
      locale: const Locale('es', 'CO'),
      supportedLocales: const <Locale>[
        Locale('es', 'CO'),
        Locale('es'),
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF7F9FB),
        appBarTheme: AppBarTheme(
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          elevation: 0,
          scrolledUnderElevation: 1,
        ),
      ),
      home: const CashflowMatrixScreen(),
    );
  }
}
