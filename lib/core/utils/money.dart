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

    // Evitar "-CA$0" para montos negativos menores a CA$0.50
    if (absDollars < 0.5) return '${currencySymbol}0';

    final prefix = isNegative ? '-$currencySymbol' : currencySymbol;

    // Evitar "CA$1000.0k" cuando redondea a 1M
    if (absDollars >= 999950) {
      final millions = absDollars / 1000000.0;
      final rounded = (millions * 10).round() / 10.0;
      final str = rounded == rounded.roundToDouble()
          ? rounded.toStringAsFixed(0)
          : rounded.toStringAsFixed(1);
      return '$prefix${str}M';
    }
    // Evitar "CA$1000" sin sufijo k cuando redondea a 1k
    if (absDollars >= 999.5) {
      final thousands = absDollars / 1000.0;
      final rounded = (thousands * 10).round() / 10.0;
      final str = rounded == rounded.roundToDouble()
          ? rounded.toStringAsFixed(0)
          : rounded.toStringAsFixed(1);
      return '$prefix${str}k';
    }
    return '$prefix${absDollars.round()}';
  }

  static final RegExp _digitsOnly = RegExp(r'^\d+$');
  static final RegExp _commaThousands = RegExp(r'^[1-9]\d{0,2}(?:,\d{3})+$');
  static final RegExp _multiDotThousands = RegExp(
    r'^[1-9]\d{0,2}(?:\.\d{3}){2,}$',
  );

  /// Parsea una entrada del usuario en dólares canadienses (CAD) a centavos enteros.
  ///
  /// Acepta formatos canadienses e hispanos válidos:
  /// - `1500` -> 150000 centavos
  /// - `1,500` -> 150000 centavos
  /// - `1,500.50` / `1500.50` / `CA$1,500.50` -> 150050 centavos
  /// - `1500,50` / `1.500,50` -> 150050 centavos
  /// - `-950.25` -> -95025 centavos
  ///
  /// Rechaza entradas ambiguas o malformadas (ej. `0.125`, `1234.567`, `1.2.3`,
  /// `.-12`) devolviendo `null`.
  static int? tryParseToCents(String rawInput) {
    final trimmed = rawInput
        .replaceAll(RegExp(r'CA\$|CAD|\$', caseSensitive: false), '')
        .replaceAll(' ', '')
        .trim();
    if (trimmed.isEmpty) return null;

    var isNegative = false;
    var unsigned = trimmed;
    if (unsigned.startsWith('-')) {
      isNegative = true;
      unsigned = unsigned.substring(1);
    } else if (unsigned.startsWith('+')) {
      unsigned = unsigned.substring(1);
    }
    if (unsigned.isEmpty) return null;

    final int? absCents = _parseUnsignedToCents(unsigned);
    if (absCents == null) return null;
    if (absCents == 0) return 0;
    return isNegative ? -absCents : absCents;
  }

  static int? _parseUnsignedToCents(String unsigned) {
    final hasDot = unsigned.contains('.');
    final hasComma = unsigned.contains(',');

    // Ambos separadores presentes: el último define el separador decimal.
    if (hasDot && hasComma) {
      final lastDot = unsigned.lastIndexOf('.');
      final lastComma = unsigned.lastIndexOf(',');
      if (lastDot > lastComma) {
        // Formato canadiense: 1,500.50
        return _parseWithDecimalSeparator(
          unsigned,
          decimalSep: '.',
          groupSep: ',',
        );
      }
      // Formato europeo/latam: 1.500,50
      return _parseWithDecimalSeparator(
        unsigned,
        decimalSep: ',',
        groupSep: '.',
      );
    }

    if (hasDot) {
      // Múltiples puntos solo válidos como agrupación estricta de miles (ej. 1.500.000)
      if (_multiDotThousands.hasMatch(unsigned)) {
        final parsed = int.tryParse(unsigned.replaceAll('.', ''));
        return parsed == null ? null : parsed * 100;
      }
      // Un único punto en CAD es siempre separador decimal con 1..2 dígitos
      return _parseWithDecimalSeparator(
        unsigned,
        decimalSep: '.',
        groupSep: '',
      );
    }

    if (hasComma) {
      // Coma como separador de miles estricto (ej. 1,500 o 1,500,000)
      if (_commaThousands.hasMatch(unsigned)) {
        final parsed = int.tryParse(unsigned.replaceAll(',', ''));
        return parsed == null ? null : parsed * 100;
      }
      // Coma como separador decimal (ej. 1500,50)
      return _parseWithDecimalSeparator(
        unsigned,
        decimalSep: ',',
        groupSep: '',
      );
    }

    if (!_digitsOnly.hasMatch(unsigned)) return null;
    final parsed = int.tryParse(unsigned);
    return parsed == null ? null : parsed * 100;
  }

  static int? _parseWithDecimalSeparator(
    String unsigned, {
    required String decimalSep,
    required String groupSep,
  }) {
    final parts = unsigned.split(decimalSep);
    if (parts.length != 2) return null;

    final rawIntegerPart = parts[0];
    final decimalPart = parts[1];

    if (rawIntegerPart.isEmpty) return null;
    if (!RegExp(r'^\d{1,2}$').hasMatch(decimalPart)) return null;

    final String integerDigits;
    if (groupSep.isEmpty) {
      if (!_digitsOnly.hasMatch(rawIntegerPart)) return null;
      integerDigits = rawIntegerPart;
    } else if (rawIntegerPart.contains(groupSep)) {
      final escapedGroup = RegExp.escape(groupSep);
      final strictGrouped = RegExp(
        '^[1-9]\\d{0,2}(?:$escapedGroup\\d{3})+\$',
      );
      if (!strictGrouped.hasMatch(rawIntegerPart)) return null;
      integerDigits = rawIntegerPart.replaceAll(groupSep, '');
    } else {
      if (!_digitsOnly.hasMatch(rawIntegerPart)) return null;
      integerDigits = rawIntegerPart;
    }

    final absUnits = int.tryParse(integerDigits);
    if (absUnits == null) return null;
    final centsFraction = int.parse(decimalPart.padRight(2, '0'));
    return absUnits * 100 + centsFraction;
  }
}
