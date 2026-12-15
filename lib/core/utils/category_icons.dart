import 'package:flutter/material.dart';

/// Catálogo de íconos constantes de Material Icons para categorías.
///
/// Resolver `iconCodePoint` mediante un mapa de constantes permite conservar el
/// tree-shaking de fuentes de íconos en builds release (Web, móvil y escritorio)
/// y sirve además como selector de íconos para el CRUD de categorías (Fase 3).
class CategoryIcons {
  const CategoryIcons._();

  static const List<IconData> palette = <IconData>[
    Icons.work_outline,
    Icons.attach_money,
    Icons.trending_up,
    Icons.savings_outlined,
    Icons.home_outlined,
    Icons.bolt_outlined,
    Icons.water_drop_outlined,
    Icons.wifi,
    Icons.shopping_cart_outlined,
    Icons.restaurant_outlined,
    Icons.local_cafe_outlined,
    Icons.directions_bus_outlined,
    Icons.directions_car_outlined,
    Icons.local_gas_station_outlined,
    Icons.subscriptions_outlined,
    Icons.movie_outlined,
    Icons.flight_outlined,
    Icons.medical_services_outlined,
    Icons.school_outlined,
    Icons.fitness_center_outlined,
    Icons.pets_outlined,
    Icons.card_giftcard_outlined,
    Icons.checkroom_outlined,
    Icons.credit_card_outlined,
    Icons.account_balance_outlined,
    Icons.receipt_long_outlined,
    Icons.folder_outlined,
    Icons.category_outlined,
  ];

  static const List<Color> colorPalette = <Color>[
    Color(0xFF1B8A5A), // Verde ingresos
    Color(0xFF00796B), // Teal
    Color(0xFF0F5E78), // Azul petróleo
    Color(0xFF3949AB), // Índigo
    Color(0xFF0277BD), // Azul
    Color(0xFF7B1FA2), // Púrpura
    Color(0xFFC2185B), // Fucsia
    Color(0xFFC62828), // Rojo
    Color(0xFFEF6C00), // Naranja
    Color(0xFFF9A825), // Ámbar
    Color(0xFF5D4037), // Café
    Color(0xFF455A64), // Gris azulado
  ];

  static final Map<int, IconData> _byCodePoint = <int, IconData>{
    for (final icon in palette) icon.codePoint: icon,
  };

  /// Devuelve el [IconData] constante asociado a [codePoint], o
  /// [Icons.category_outlined] como respaldo seguro.
  static IconData fromCodePoint(int codePoint) {
    return _byCodePoint[codePoint] ?? Icons.category_outlined;
  }
}
