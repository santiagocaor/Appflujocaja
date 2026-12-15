import 'package:intl/intl.dart';

/// Utilidades de dinero para pesos colombianos (COP / es_CO).
///
/// Todos los montos se almacenan internamente como enteros en centavos (`int`).
/// 1 COP = 100 centavos. Nunca se usa `double` para almacenar o acumular dinero.
class Money {
  const Money._();

  static const String currencyCode = 'COP';
  static const String locale = 'es_CO';

  static final NumberFormat _wholeCopFormat = NumberFormat('#,##0', locale);

  static final NumberFormat _decimalCopFormat = NumberFormat(
    '#,##0.00',
    locale,
  );

  /// Convierte pesos (ej. `1500000` o `2500.50`) a centavos enteros.
  static int fromPesos(num pesos) => (pesos * 100).round();

  /// Formatea un monto en centavos a moneda COP (`es_CO`).
  ///
  /// Si no tiene fracción de centavos (`cents % 100 == 0`), muestra formato
  /// entero limpio típico de COP (ej. `$ 1.500.000`). Si tiene centavos, muestra
  /// 2 decimales (ej. `$ 1.500.000,50`).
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
        ? _decimalCopFormat.format(absCents / 100.0)
        : _wholeCopFormat.format(absCents ~/ 100);

    final withSymbol = '\$ $formattedNumber';

    if (isNegative) {
      return '-$withSymbol';
    }
    if (showPlusSign && cents > 0) {
      return '+$withSymbol';
    }
    return withSymbol;
  }

  /// Formatea un monto en centavos sin símbolo de moneda, ideal para
  /// prellenar campos de texto editables (ej. `1.500.000`, `-450.000`, `1.250,50`).
  static String formatForInput(int cents) {
    final isNegative = cents < 0;
    final absCents = cents.abs();
    final hasFraction = absCents % 100 != 0;

    final formattedNumber = hasFraction
        ? _decimalCopFormat.format(absCents / 100.0)
        : _wholeCopFormat.format(absCents ~/ 100);

    return isNegative ? '-$formattedNumber' : formattedNumber;
  }

  /// Formato compacto en COP ideal para ejes de gráficos (ej. `$2,4M`, `$450k`, `-$850k`).
  static String formatCompact(int cents) {
    if (cents == 0) return r'$0';
    final isNegative = cents < 0;
    final absPesos = cents.abs() / 100.0;
    final prefix = isNegative ? r'-$' : r'$';

    if (absPesos >= 1000000) {
      final millions = absPesos / 1000000.0;
      final str = millions == millions.roundToDouble()
          ? millions.toStringAsFixed(0)
          : millions.toStringAsFixed(1).replaceAll('.', ',');
      return '$prefix${str}M';
    }
    if (absPesos >= 1000) {
      final thousands = absPesos / 1000.0;
      final str = thousands == thousands.roundToDouble()
          ? thousands.toStringAsFixed(0)
          : thousands.toStringAsFixed(0);
      return '$prefix${str}k';
    }
    return '$prefix${absPesos.round()}';
  }

  /// Parsea una entrada del usuario en pesos COP a centavos enteros.
  ///
  /// Acepta formatos como:
  /// - `150000` -> 15000000 centavos
  /// - `1.500.000` -> 150000000 centavos
  /// - `1.500.000,50` -> 150000050 centavos
  /// - `1500.50` -> 150050 centavos
  ///
  /// Devuelve `null` si el texto no es un número válido.
  static int? tryParsePesosToCents(String rawInput) {
    final trimmed = rawInput
        .replaceAll(r'$', '')
        .replaceAll('COP', '')
        .replaceAll(' ', '')
        .trim();
    if (trimmed.isEmpty) return null;

    // Caso formato es_CO con coma decimal: ej. 1.500.000,50 o 2500,5
    if (trimmed.contains(',')) {
      final parts = trimmed.split(',');
      if (parts.length != 2) return null;
      final integerPart = parts[0].replaceAll('.', '');
      final decimalPart = parts[1];
      if (!RegExp(r'^-?\d+$').hasMatch(integerPart)) return null;
      if (!RegExp(r'^\d{1,2}$').hasMatch(decimalPart)) return null;

      final isNegative = integerPart.startsWith('-');
      final absPesos = int.parse(integerPart).abs();
      final centsFraction = int.parse(decimalPart.padRight(2, '0'));
      final total = absPesos * 100 + centsFraction;
      return isNegative ? -total : total;
    }

    // Sin coma: puede tener puntos como separadores de miles (1.500.000) o
    // un único punto decimal con 1-2 dígitos (1500.50).
    if (trimmed.contains('.')) {
      final dotParts = trimmed.split('.');
      final looksLikeThousands =
          dotParts.length > 2 ||
          (dotParts.length == 2 && dotParts[1].length == 3);
      if (looksLikeThousands) {
        final digitsOnly = trimmed.replaceAll('.', '');
        final parsed = int.tryParse(digitsOnly);
        return parsed == null ? null : parsed * 100;
      }
      if (dotParts.length == 2 &&
          RegExp(r'^-?\d+$').hasMatch(dotParts[0]) &&
          RegExp(r'^\d{1,2}$').hasMatch(dotParts[1])) {
        final isNegative = dotParts[0].startsWith('-');
        final absPesos = int.parse(dotParts[0]).abs();
        final centsFraction = int.parse(dotParts[1].padRight(2, '0'));
        final total = absPesos * 100 + centsFraction;
        return isNegative ? -total : total;
      }
      return null;
    }

    final parsed = int.tryParse(trimmed);
    return parsed == null ? null : parsed * 100;
  }
}
