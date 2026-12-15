import 'package:intl/intl.dart';

/// Utilidades de dinero para dólares canadienses (CAD / en_CA).
///
/// Todos los montos se almacenan internamente como enteros en centavos (`int`).
/// 1 CAD = 100 centavos. Nunca se usa `double` para almacenar o acumular dinero.
class Money {
  const Money._();

  static const String currencyCode = 'CAD';
  static const String currencySymbol = r'CA$';
  static const String locale = 'en_CA';

  static final NumberFormat _wholeCadFormat = NumberFormat('#,##0', locale);

  static final NumberFormat _decimalCadFormat = NumberFormat(
    '#,##0.00',
    locale,
  );

  /// Convierte dólares canadienses (ej. `1850` o `125.50`) a centavos enteros.
  static int fromDollars(num dollars) => (dollars * 100).round();

  /// Formatea un monto en centavos a dólares canadienses (`CAD` / `en_CA`).
  ///
  /// Si no tiene fracción de centavos (`cents % 100 == 0`), muestra formato
  /// entero limpio (ej. `CA$1,850`). Si tiene centavos, muestra 2 decimales
  /// (ej. `CA$1,850.50`).
  static String format(
    int cents, {
    bool showPlusSign = false,
    bool emptyIfZero = false,
  }) {
    if (emptyIfZero && cents == 0) {
      return '—';
    }

    final isNegative = cents < 0;
    final absCents = cents.abs();
    final hasFraction = absCents % 100 != 0;

    final formattedNumber = hasFraction
        ? _decimalCadFormat.format(absCents / 100.0)
        : _wholeCadFormat.format(absCents ~/ 100);

    final withSymbol = '$currencySymbol$formattedNumber';

    if (isNegative) {
      return '-$withSymbol';
    }
    if (showPlusSign && cents > 0) {
      return '+$withSymbol';
    }
    return withSymbol;
  }

  /// Formatea un monto en centavos sin símbolo de moneda, ideal para
  /// prellenar campos de texto editables (ej. `1,850`, `-950`, `1,250.50`).
  static String formatForInput(int cents) {
    final isNegative = cents < 0;
    final absCents = cents.abs();
    final hasFraction = absCents % 100 != 0;

    final formattedNumber = hasFraction
        ? _decimalCadFormat.format(absCents / 100.0)
        : _wholeCadFormat.format(absCents ~/ 100);

    return isNegative ? '-$formattedNumber' : formattedNumber;
  }

  /// Formato compacto en CAD ideal para ejes de gráficos (ej. `CA$2.4M`, `CA$4.2k`, `-CA$950`).
  static String formatCompact(int cents) {
    if (cents == 0) return '${currencySymbol}0';
    final isNegative = cents < 0;
    final absDollars = cents.abs() / 100.0;
    final prefix = isNegative ? '-$currencySymbol' : currencySymbol;

    if (absDollars >= 1000000) {
      final millions = absDollars / 1000000.0;
      final str = millions == millions.roundToDouble()
          ? millions.toStringAsFixed(0)
          : millions.toStringAsFixed(1);
      return '$prefix${str}M';
    }
    if (absDollars >= 1000) {
      final thousands = absDollars / 1000.0;
      final str = thousands == thousands.roundToDouble()
          ? thousands.toStringAsFixed(0)
          : thousands.toStringAsFixed(1);
      return '$prefix${str}k';
    }
    return '$prefix${absDollars.round()}';
  }

  /// Parsea una entrada del usuario en dólares canadienses (CAD) a centavos enteros.
  ///
  /// Acepta formatos canadienses e hispanos comunes:
  /// - `1500` -> 150000 centavos
  /// - `1,500` -> 150000 centavos
  /// - `1,500.50` / `1500.50` / `CA$1,500.50` -> 150050 centavos
  /// - `1500,50` / `1.500,50` -> 150050 centavos
  /// - `-950.25` -> -95025 centavos
  ///
  /// Devuelve `null` si el texto no es un número válido.
  static int? tryParseToCents(String rawInput) {
    final trimmed = rawInput
        .replaceAll(RegExp(r'CA\$|CAD|\$', caseSensitive: false), '')
        .replaceAll(' ', '')
        .trim();
    if (trimmed.isEmpty) return null;

    final hasDot = trimmed.contains('.');
    final hasComma = trimmed.contains(',');

    // Ambos separadores presentes: el último define el separador decimal.
    if (hasDot && hasComma) {
      final lastDot = trimmed.lastIndexOf('.');
      final lastComma = trimmed.lastIndexOf(',');
      if (lastDot > lastComma) {
        // Formato canadiense: 1,500.50
        return _parseWithDecimalSeparator(trimmed, decimalSep: '.', groupSep: ',');
      }
      // Formato europeo/latam: 1.500,50
      return _parseWithDecimalSeparator(trimmed, decimalSep: ',', groupSep: '.');
    }

    if (hasDot) {
      final parts = trimmed.split('.');
      final looksLikeThousands =
          parts.length > 2 || (parts.length == 2 && parts[1].length == 3);
      if (looksLikeThousands) {
        final digitsOnly = trimmed.replaceAll('.', '');
        final parsed = int.tryParse(digitsOnly);
        return parsed == null ? null : parsed * 100;
      }
      return _parseWithDecimalSeparator(trimmed, decimalSep: '.', groupSep: '');
    }

    if (hasComma) {
      final parts = trimmed.split(',');
      final looksLikeThousands =
          parts.length > 2 || (parts.length == 2 && parts[1].length == 3);
      if (looksLikeThousands) {
        final digitsOnly = trimmed.replaceAll(',', '');
        final parsed = int.tryParse(digitsOnly);
        return parsed == null ? null : parsed * 100;
      }
      return _parseWithDecimalSeparator(trimmed, decimalSep: ',', groupSep: '');
    }

    final parsed = int.tryParse(trimmed);
    return parsed == null ? null : parsed * 100;
  }

  static int? _parseWithDecimalSeparator(
    String input, {
    required String decimalSep,
    required String groupSep,
  }) {
    final parts = input.split(decimalSep);
    if (parts.length != 2) return null;
    final integerPart = groupSep.isEmpty
        ? parts[0]
        : parts[0].replaceAll(groupSep, '');
    final decimalPart = parts[1];

    if (!RegExp(r'^-?\d+$').hasMatch(integerPart)) return null;
    if (!RegExp(r'^\d{1,2}$').hasMatch(decimalPart)) return null;

    final isNegative = integerPart.startsWith('-');
    final absUnits = int.parse(integerPart).abs();
    final centsFraction = int.parse(decimalPart.padRight(2, '0'));
    final total = absUnits * 100 + centsFraction;
    return isNegative ? -total : total;
  }
}
