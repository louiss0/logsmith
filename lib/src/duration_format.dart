/// Formats [duration] as adaptive compact terminal text.
///
/// Terminal rendering uses human-friendly duration units while records keep
/// typed `Duration` values and structured/machine formats keep integer
/// microseconds:
///
/// - below 1 ms: integer microseconds (`842µs`);
/// - below 1 s: milliseconds (`12ms`, `12.5ms`);
/// - below 1 min: seconds (`1.4s`);
/// - 1 min or longer: the largest two units (`2m 3s`, `1h 4m`, `3d 4h`).
///
/// Fractional values use at most three decimal places. Extra precision is
/// truncated rather than rounded so a value can never render as the next unit
/// boundary, and trailing fractional zeros are removed. Negative durations are
/// prefixed with `-`.
String formatCompactDuration(Duration duration) {
  final micros = duration.inMicroseconds;
  if (micros < 0) {
    return '-${formatCompactDuration(Duration(microseconds: -micros))}';
  }
  if (micros < 1000) return '$microsµs';
  if (micros < 1000000) return _formatScaled(micros, 1000, 'ms');
  if (micros < 60000000) return _formatScaled(micros, 1000000, 's');

  final totalSeconds = micros ~/ 1000000;
  final days = totalSeconds ~/ 86400;
  final hours = (totalSeconds % 86400) ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  return '${minutes}m ${seconds}s';
}

String _formatScaled(int totalMicros, int unitMicros, String suffix) {
  final whole = totalMicros ~/ unitMicros;
  final remainder = totalMicros % unitMicros;
  if (remainder == 0) return '$whole$suffix';
  final fraction = (remainder * 1000) ~/ unitMicros;
  if (fraction == 0) return '$whole$suffix';
  final digits = fraction
      .toString()
      .padLeft(3, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$whole.$digits$suffix';
}
