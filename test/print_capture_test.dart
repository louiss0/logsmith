import 'dart:async';

import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/src/v2/fallback_diagnostics.dart'
    show runWithAdapterDiagnosticSink;
import 'package:test/test.dart';

final class _ThrowingLogger extends Logger {
  _ThrowingLogger(this.failure);

  final Object failure;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    throw failure;
  }

  @override
  Logger withAttrs(Map<String, Object?> attrs) => this;
}

/// Runs [body] inside an outer zone that records what reaches the original
/// print path, standing in for the process-level print delegate.
List<String> _captureOriginalPrint(void Function() body) {
  final lines = <String>[];
  runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) => lines.add(line),
    ),
  );
  return lines;
}

void main() {
  group('PrintCapture', () {
    test(
      'converts one print line into one info record with capture source',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add, name: 'capture');

        final original = _captureOriginalPrint(() {
          PrintCapture.run(destination, () {
            print('captured');
          });
        });

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.info);
        expect(record.message, 'captured');
        expect(record.attrs, {
          'logsmith': {
            'capture': {'source': 'print'},
          },
        });
        expect(record.name, 'capture');
        expect(original, isEmpty);
      },
    );

    test('uses the configured severity for every captured line', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);

      PrintCapture.run(destination, () {
        print('first');
        print('second');
      }, severity: Level.warning);

      expect(records, hasLength(2));
      expect(records.map((record) => record.level), [
        Level.warning,
        Level.warning,
      ]);
      expect(records.map((record) => record.message), ['first', 'second']);
      expect(
        records.map((record) => record.attrs),
        everyElement({
          'logsmith': {
            'capture': {'source': 'print'},
          },
        }),
      );
    });

    test('preserves blank prints, embedded content, and caller newlines', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);

      final original = _captureOriginalPrint(() {
        PrintCapture.run(destination, () {
          print('');
          print('  leading and trailing  ');
          print('line one\nline two');
          print('caller terminator\n');
          print('\x1B[31mred\x1B[0m');
          print(42);
        });
      });

      expect(original, isEmpty);
      expect(records.map((record) => record.message), [
        '',
        '  leading and trailing  ',
        'line one\nline two',
        'caller terminator\n',
        '\x1B[31mred\x1B[0m',
        '42',
      ]);
    });

    test('does not capture prints outside the dynamic region', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);

      final original = _captureOriginalPrint(() {
        print('before');
        PrintCapture.run(destination, () {
          print('inside');
        });
        print('after');
      });

      expect(records.map((record) => record.message), ['inside']);
      expect(original, ['before', 'after']);
    });

    test('returns the body result and captures async zone work', () async {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);

      final syncResult = PrintCapture.run(destination, () {
        print('sync');
        return 42;
      });
      expect(syncResult, 42);

      final futureResult = await PrintCapture.run(destination, () async {
        print('before await');
        await Future<void>.delayed(Duration.zero);
        print('after await');
        scheduleMicrotask(() => print('microtask'));
        await Future<void>.delayed(Duration.zero);
        return 'done';
      });
      expect(futureResult, 'done');
      expect(records.map((record) => record.message), [
        'sync',
        'before await',
        'after await',
        'microtask',
      ]);
    });

    test('captures async callbacks that complete after run returns', () async {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final gate = Completer<void>();

      final pending = PrintCapture.run(destination, () async {
        await gate.future;
        print('late callback');
      });
      gate.complete();
      await pending;

      expect(records.map((record) => record.message), ['late callback']);
    });

    test('tee converts first, then forwards to the parent print path', () {
      final events = <String>[];
      final records = <Record>[];
      final destination = CallbackLogger((record) {
        records.add(record);
        events.add('record:${record.message}');
      });

      runZoned(
        () {
          PrintCapture.run(destination, () {
            print('hello');
          }, tee: true);
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => events.add('raw:$line'),
        ),
      );

      expect(records.map((record) => record.message), ['hello']);
      expect(events, ['record:hello', 'raw:hello']);
    });

    test('nested scopes are innermost-wins with outer capture resuming', () {
      final outerMessages = <String>[];
      final innerMessages = <String>[];
      final outerDestination = CallbackLogger(
        (record) => outerMessages.add(record.message),
      );
      final innerDestination = CallbackLogger(
        (record) => innerMessages.add(record.message),
      );

      final original = _captureOriginalPrint(() {
        PrintCapture.run(outerDestination, () {
          print('outer before');
          PrintCapture.run(innerDestination, () {
            print('inner only');
          });
          print('outer after');
        });
      });

      expect(outerMessages, ['outer before', 'outer after']);
      expect(innerMessages, ['inner only']);
      expect(original, isEmpty);
    });

    test('nested tee deliberately chains output into the outer scope', () {
      final outerRecords = <Record>[];
      final innerRecords = <Record>[];
      final outerDestination = CallbackLogger(outerRecords.add);
      final innerDestination = CallbackLogger(innerRecords.add);

      final original = _captureOriginalPrint(() {
        PrintCapture.run(outerDestination, () {
          PrintCapture.run(
            innerDestination,
            () {
              print('chained');
            },
            severity: Level.warning,
            tee: true,
          );
          print('outer only');
        });
      });

      expect(innerRecords.map((record) => record.message), ['chained']);
      expect(innerRecords.single.level, Level.warning);
      expect(outerRecords.map((record) => record.message), [
        'chained',
        'outer only',
      ]);
      expect(outerRecords.first.level, Level.info);
      expect(outerRecords.first.attrs, {
        'logsmith': {
          'capture': {'source': 'print'},
        },
      });
      expect(original, isEmpty);
    });

    test(
      'captured records are ordinary records for destination derivation',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add)
            .withAttrs({'component': 'legacy'});

        PrintCapture.run(destination, () {
          print('derived');
        });

        expect(records.single.attrs, {
          'component': 'legacy',
          'logsmith': {
            'capture': {'source': 'print'},
          },
        });
      },
    );

    test(
      'grouped and scoped destinations keep the capture payload top-level',
      () {
        final groupedRecords = <Record>[];
        final grouped = CallbackLogger(groupedRecords.add)
            .withGroup('legacy')
            .withAttrs({'component': 'old'});

        PrintCapture.run(grouped, () {
          print('grouped');
        });

        expect(groupedRecords.single.attrs, {
          'legacy': {'component': 'old'},
          'logsmith': {
            'capture': {'source': 'print'},
          },
        });
        expect(
          (groupedRecords.single.attrs['legacy']! as Map).containsKey(
            'logsmith',
          ),
          isFalse,
          reason: 'capture payload must not nest under the group path',
        );

        final scopedRecords = <Record>[];
        final scope = CallbackLogger(scopedRecords.add).startScope('legacy');
        PrintCapture.run(scope, () {
          print('scoped');
        });
        scope.end();

        expect(scopedRecords, hasLength(3));
        expect(scopedRecords[1].attrs, {
          'logsmith': {
            'capture': {'source': 'print'},
            'scope': {
              'id': 'scope-1',
              'path': ['legacy'],
              'depth': 1,
            },
          },
        });
      },
    );

    test('caller attrs cannot overwrite the reserved capture source', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add).withAttrs({
        'logsmith': {
          'capture': {'source': 'forged', 'extra': true},
          'other': 1,
        },
      });

      PrintCapture.run(destination, () {
        print('captured');
      });

      expect(records.single.attrs, {
        'logsmith': {
          'capture': {'source': 'print', 'extra': true},
          'other': 1,
        },
      });
    });

    test('destination print output is recursion-protected and forwarded', () {
      final records = <Record>[];
      final destination = CallbackLogger((record) {
        records.add(record);
        print('destination echo');
      });

      final original = _captureOriginalPrint(() {
        PrintCapture.run(destination, () {
          print('input');
        });
      });

      expect(records.map((record) => record.message), ['input']);
      expect(original, ['destination echo']);
    });

    test('recursion guard is shared across nested capture scopes', () {
      final outerRecords = <Record>[];
      final innerRecords = <Record>[];
      final outerDestination = CallbackLogger(outerRecords.add);
      final innerDestination = CallbackLogger((record) {
        innerRecords.add(record);
        print('inner echo');
      });

      final original = _captureOriginalPrint(() {
        PrintCapture.run(outerDestination, () {
          PrintCapture.run(innerDestination, () {
            print('input');
          });
        });
      });

      expect(outerRecords, isEmpty);
      expect(innerRecords.map((record) => record.message), ['input']);
      expect(original, ['inner echo']);
    });

    test('destination failures are contained, observed, and still teed', () {
      final errors = <Object>[];
      final stacks = <StackTrace>[];
      final destination = _ThrowingLogger(StateError('destination down'));

      final original = _captureOriginalPrint(() {
        PrintCapture.run(
          destination,
          () {
            print('teed');
          },
          tee: true,
          onError: (error, stackTrace) {
            errors.add(error);
            stacks.add(stackTrace);
          },
        );
      });

      expect(errors, [isA<StateError>()]);
      expect((errors.single as StateError).message, 'destination down');
      expect(stacks.single, isA<StackTrace>());
      expect(original, ['teed']);
    });

    test('error hook output is guarded from recapture', () {
      final destination = _ThrowingLogger(StateError('destination down'));

      final original = _captureOriginalPrint(() {
        PrintCapture.run(
          destination,
          () {
            print('line');
          },
          onError: (error, stackTrace) {
            print('hook saw $error');
          },
        );
      });

      expect(original, ['hook saw Bad state: destination down']);
    });

    test('onError hook failures are contained as guarded diagnostics', () {
      final diagnostics = StringBuffer();
      final destination = _ThrowingLogger(StateError('destination down'));

      expect(() {
        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () => PrintCapture.run(
            destination,
            () {
              print('line');
            },
            onError: (error, stackTrace) {
              throw StateError('hook failed');
            },
          ),
        );
      }, returnsNormally);

      final text = diagnostics.toString();
      expect(text, contains('logsmith: capture failed'));
      expect(text, contains('destination down'));
      expect(text, contains('onError hook failed'));
      expect(text, contains('hook failed'));
    });

    test('without onError, destination failures use guarded diagnostics', () {
      final diagnostics = StringBuffer();
      final destination = _ThrowingLogger(StateError('destination down'));

      expect(() {
        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () => PrintCapture.run(destination, () {
            print('line');
          }),
        );
      }, returnsNormally);

      expect(
        diagnostics.toString(),
        contains('logsmith: capture failed: Bad state: destination down'),
      );
    });

    test('body errors propagate normally in sync and async bodies', () {
      final destination = CallbackLogger((_) {});

      expect(
        () => PrintCapture.run(
          destination,
          () => throw StateError('sync body failed'),
        ),
        throwsStateError,
      );
      expect(
        PrintCapture.run(destination, () async {
          await Future<void>.delayed(Duration.zero);
          throw StateError('async body failed');
        }),
        throwsStateError,
      );
    });
  });
}
