import 'package:logsmith/logsmith.dart';

const emitter = Emitter();
final time = DateTime.utc(2026, 11, 25, 14, 30);
const levels = [
  Level.trace,
  Level.debug,
  Level.info,
  Level.success,
  Level.warning,
  Level.error,
  Level.fatal,
  Level.custom(2, 'NOTICE'),
];

Record sample({
  LoggerKind kind = LoggerKind.boxed,
  Level level = Level.success,
  String message = 'Deployment complete\nAll health checks passed',
}) => Record(
  time: time,
  name: 'showcase',
  kind: kind,
  level: level,
  message: message,
  attrs: {
    'version': '1.0.0',
    'status': 200,
    'healthy': true,
    'elapsed': const Duration(milliseconds: 42),
    'regions': ['eu-west', 'us-east'],
    'service': {'name': 'api', 'replicas': 3},
  },
);

String badges(Theme theme) => levels
    .map((level) {
      final badge = theme.badgeFor(level);
      return badge.style.apply(' ${badge.label} ');
    })
    .join(' ');
