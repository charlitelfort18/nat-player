import 'package:intl/intl.dart';

/// Lightweight in-memory diagnostic logger for NAT Player.
/// Automatically keeps the latest 120 entries and redacts sensitive tokens
/// so logs are safe to copy and share when troubleshooting.
class AppLogger {
  AppLogger._();
  static final AppLogger instance = AppLogger._();

  static const _maxEntries = 120;
  final List<String> _entries = [];
  final _timeFmt = DateFormat('HH:mm:ss');

  List<String> get entries => List.unmodifiable(_entries);

  void log(String tag, String message) {
    final ts = _timeFmt.format(DateTime.now());
    final safe = _redact(message);
    _entries.insert(0, '[$ts] [$tag] $safe');
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
  }

  void clear() => _entries.clear();

  String dump() => _entries.isEmpty
      ? 'No diagnostic logs recorded yet.'
      : _entries.join('\n');

  static String _redact(String input) {
    return input
        .replaceAll(RegExp(r'api_key=[^&\s]+', caseSensitive: false), 'api_key=***')
        .replaceAll(RegExp(r'Token="[^"]+"', caseSensitive: false), 'Token="***"');
  }
}
