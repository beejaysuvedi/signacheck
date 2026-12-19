/// Small formatting helpers (kept dependency-free on purpose).
abstract class Formatters {
  /// Clock the time-dependent helpers read from.
  ///
  /// Production always uses the real time; widget tests pin it so a
  /// golden recorded with "Good morning" does not start failing the
  /// moment the clock strikes noon (the dashboard greeting changes at
  /// 12:00 and 17:00).
  static DateTime Function() now = DateTime.now;

  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// e.g. "14 Dec 2026, 10:24 AM"
  static String dateTime(DateTime value) {
    final String date = '${value.day} ${_months[value.month - 1]} ${value.year}';
    final String period = value.hour < 12 ? 'AM' : 'PM';
    final int hour12 = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final String minute = value.minute.toString().padLeft(2, '0');
    return '$date, $hour12:$minute $period';
  }

  /// e.g. "14 Dec 2026"
  static String date(DateTime value) =>
      '${value.day} ${_months[value.month - 1]} ${value.year}';

  /// Friendly dashboard greeting based on the time of day.
  static String greeting(DateTime now) {
    final int hour = now.hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }
}
