import 'dart:ui';

extension ColorExtension on Color {
  String get toRgbString =>
      '${(r * 255.0).round().clamp(0, 255)},'
      '${(g * 255.0).round().clamp(0, 255)},'
      '${(b * 255.0).round().clamp(0, 255)}';
}
