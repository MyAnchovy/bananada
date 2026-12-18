/// Locale-independent Russian date formatting helpers (date-only for check-ins
/// to enforce the anti-stalking privacy invariant).
final class RussianDateFormat {
  const RussianDateFormat._();

  static const List<String> _monthsGenitive = <String>[
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря',
  ];

  /// Formats a calendar date without time, e.g. `18 декабря 2026`.
  static String dateOnly(DateTime date) {
    final month = _monthsGenitive[(date.month - 1).clamp(0, 11)];
    return '${date.day} $month ${date.year}';
  }

  /// Formats an ISO `YYYY-MM-DD` date string without hours or minutes.
  static String fromIsoDateString(String raw) {
    final trimmed = raw.trim();
    final parts = trimmed.split('-');
    if (parts.length >= 3) {
      final year = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      final day = int.tryParse(parts[2].substring(0, parts[2].length.clamp(0, 2)));
      if (year != null && month != null && day != null && month >= 1 && month <= 12) {
        return dateOnly(DateTime(year, month, day));
      }
    }
    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      return dateOnly(parsed);
    }
    return trimmed;
  }

  /// Formats a [DateTime] into `YYYY-MM-DD` for PostgreSQL `DATE` parameters.
  static String toIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
