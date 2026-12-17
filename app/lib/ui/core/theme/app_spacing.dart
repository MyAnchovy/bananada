import 'package:material_ui/material_ui.dart';

/// Unified 4dp / 8dp spacing, padding, and corner-radius tokens for «Бананада».
final class AppSpacing {
  const AppSpacing._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;

  static const EdgeInsets screenListPadding = EdgeInsets.fromLTRB(
    md,
    xs,
    md,
    xl,
  );
  static const EdgeInsets cardPadding = EdgeInsets.all(md);
  static const EdgeInsets dialogInset = EdgeInsets.symmetric(
    horizontal: lg,
    vertical: xl,
  );
  static const EdgeInsets dialogPadding = EdgeInsets.all(xl);
  static const EdgeInsets sheetFooterPadding = EdgeInsets.symmetric(
    horizontal: md,
    vertical: sm,
  );

  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusCard = 16;
  static const double radiusSheet = 20;
}
