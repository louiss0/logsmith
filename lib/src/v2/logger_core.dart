import 'dart:async';

import '../attr.dart';
import '../isolate_identity.dart';
import '../level.dart';
import 'record.dart';

/// Shared record-building machinery for built-in v2 logger implementations.
///
/// This is intentionally outside the public [Logger] interface: controlled
/// inheritance remains the custom extension seam, while built-ins compose this
/// machinery to apply validation, immutable attrs, and metadata capture
/// consistently.
final class LoggerCore {
  LoggerCore({
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) : this._(
         captureCaller: captureCaller,
         captureIsolate: captureIsolate,
         zoneAttrs: zoneAttrs,
         attrs: const {},
       );

  LoggerCore._({
    required this.captureCaller,
    required this.captureIsolate,
    required Map<String, Object?> zoneAttrs,
    required Map<String, Object?> attrs,
  }) : _zoneAttrs = Map.unmodifiable(zoneAttrs),
       _attrs = Map.unmodifiable(normalizeAttrs(attrs));

  final bool captureCaller;
  final bool captureIsolate;
  final Map<String, Object?> _zoneAttrs;
  final Map<String, Object?> _attrs;

  /// Validates and snapshots [attrs], then derives core state with those attrs
  /// merged over earlier persistent attrs.
  LoggerCore derive(Map<String, Object?> attrs) {
    final normalized = normalizeAttrs(attrs);
    return LoggerCore._(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: _zoneAttrs,
      attrs: {..._attrs, ...normalized},
    );
  }

  /// Builds an immutable [Record] using the v2 shared attr and metadata rules.
  Record buildRecord({
    required String? name,
    required Level level,
    required String message,
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final zone = Zone.current;
    return Record(
      time: DateTime.now(),
      level: level,
      message: message,
      attrs: {..._readZoneAttrs(zone), ..._attrs, ...attrs},
      name: name,
      error: error,
      stackTrace: error != null && stackTrace == null
          ? StackTrace.current
          : stackTrace,
      caller: captureCaller ? _captureCaller() : null,
      isolate: captureIsolate ? IsolateIdentity.capture() : null,
    );
  }

  Map<String, Object?> _readZoneAttrs(Zone zone) => {
    for (final MapEntry(:key, :value) in _zoneAttrs.entries)
      if (zone[value] != null) key: zone[value],
  };

  /// Walks the current stack to the first frame outside logsmith itself.
  static String? _captureCaller() {
    final frame = RegExp(r'([\w:.\/\\-]+):(\d+):(\d+)');
    for (final line in StackTrace.current.toString().split('\n')) {
      final match = frame.firstMatch(line);
      if (match == null) continue;
      final uri = match.group(1)!;
      if (uri.contains('package:logsmith/src/')) continue;
      if (uri.contains('dart:')) continue;
      return '$uri:${match.group(2)}:${match.group(3)}';
    }
    return null;
  }
}
