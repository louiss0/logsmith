import 'package:logsmith/logsmith.dart';

void main() {
  final log = MachineLogger(name: 'deploy');
  final rollout = log.withAttrs({
    'pipeline': 'release',
    'run_id': 'run-834',
    'service': 'api',
  });

  rollout.info(
    'rollout started',
    attrs: {'version': '2026.12.02', 'strategy': 'canary'},
  );

  rollout.log(
    const Level.custom(2, 'NOTICE'),
    'canary is healthy',
    attrs: {
      'traffic_percent': 5,
      'checks': {'http': true, 'queue': true},
    },
  );

  try {
    throw StateError('5xx responses exceeded the rollback threshold');
  } catch (error, stackTrace) {
    rollout.error(
      'canary rollback started',
      attrs: {'traffic_percent': 0, 'reason': '5xx spike'},
      error: error,
      stackTrace: stackTrace,
    );
  }

  final logfmt = MachineLogger.logfmt(name: 'deploy');
  logfmt.warning(
    'rollout required operator attention',
    attrs: {'service': 'api', 'run_id': 'run-834'},
  );
}
