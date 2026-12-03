import 'package:logsmith/logsmith.dart';

void main() {
  final log = TerminalLogger.singleLine(
    name: 'checkout',
    themeMode: TerminalThemeMode.passive,
    maxMessageWidth: 100,
    maxValueWidth: 80,
  );

  log.info(
    'checkout service starting',
    attrs: {'port': 8080, 'environment': 'development'},
  );

  final request = log.withAttrs({
    'request_id': 'req-1042',
    'customer_id': 'cus_91',
  });

  request.success(
    'order accepted',
    attrs: {'order_id': 'ord-7341', 'total': 42.50, 'currency': 'USD'},
  );

  request.warning(
    'inventory response was slow',
    attrs: {
      'elapsed': const Duration(milliseconds: 850),
      'threshold': const Duration(milliseconds: 500),
    },
  );

  try {
    throw StateError('card declined');
  } catch (error, stackTrace) {
    request.error(
      'payment capture failed',
      attrs: {'payment_method': 'card', 'retryable': false},
      error: error,
      stackTrace: stackTrace,
    );
  }

  TerminalLogger.multiline(
    name: 'checkout-worker',
    themeMode: TerminalThemeMode.passive,
  ).warning(
    'inventory response was slow\nfalling back to cached stock counts',
    attrs: {
      'retry': {'attempt': 2, 'delay': const Duration(milliseconds: 250)},
    },
  );

  TerminalLogger.boxed(
    name: 'release',
    themeMode: TerminalThemeMode.passive,
    borderTheme: BorderTheme.rounded,
  ).success(
    'deployment complete',
    attrs: {'version': '2026.12.02', 'region': 'us-east-1'},
  );
}
