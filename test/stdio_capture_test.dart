import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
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

/// Encoding whose decoder always fails, to exercise conversion failure
/// containment without relying on built-in replacement decoders.
final class _ThrowingDecodeEncoding extends Encoding {
  const _ThrowingDecodeEncoding();

  @override
  Converter<String, List<int>> get encoder => const Latin1Encoder();

  @override
  Converter<List<int>, String> get decoder => const _ThrowingDecoder();

  @override
  String get name => 'throwing-decode';
}

final class _ThrowingDecoder extends Converter<List<int>, String> {
  const _ThrowingDecoder();

  @override
  String convert(List<int> input) {
    throw const FormatException('decoder unavailable');
  }
}

/// Minimal in-process stand-in for the real process streams.
///
/// Tests install it with [IOOverrides.runZoned] so tee forwarding and
/// capability delegation are observable without touching the test runner's
/// stdout or stderr.
final class _RecordingStdout implements Stdout {
  final List<List<int>> chunks = [];
  final List<String> writes = [];
  final List<Object> errors = [];
  int flushes = 0;
  int closes = 0;

  @override
  bool hasTerminal = true;

  @override
  int terminalColumns = 120;

  @override
  int terminalLines = 40;

  @override
  bool supportsAnsiEscapes = true;

  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) {
    chunks.add(List<int>.of(data));
    writes.add(encoding.decode(data));
  }

  @override
  void write(Object? object) {
    add(encoding.encode('$object'));
  }

  @override
  void writeln([Object? object = '']) {
    add(encoding.encode('$object\n'));
  }

  @override
  void writeAll(Iterable objects, [String separator = '']) {
    write(objects.join(separator));
  }

  @override
  void writeCharCode(int charCode) {
    write(String.fromCharCode(charCode));
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    errors.add(error);
  }

  @override
  Future addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      add(chunk);
    }
  }

  @override
  Future flush() {
    flushes++;
    return Future<void>.value();
  }

  @override
  Future close() {
    closes++;
    return Future<void>.value();
  }

  @override
  Future get done => Future<void>.value();

  String get text => writes.join();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Runs [body] with recording stand-ins installed as the process streams.
T _withRecordingStreams<T>(
  _RecordingStdout stdoutStream,
  _RecordingStdout stderrStream,
  T Function() body,
) {
  return IOOverrides.runZoned(
    body,
    stdout: () => stdoutStream,
    stderr: () => stderrStream,
  );
}

/// Runs [body] with a print delegate that records what reaches the parent print
/// path.
T _withRecordingPrint<T>(List<String> lines, T Function() body) {
  return runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) => lines.add(line),
    ),
  );
}

final class _StdoutHolder {
  _StdoutHolder(this.source) : stream = stdout;

  final String source;
  final Stdout stream;

  void writeln(String line) => stream.writeln(line);
}

List<String> _messages(List<Record> records) =>
    records.map((record) => record.message).toList();

void main() {
  group('StdioCapture', () {
    test('captures stdout and stderr writes with default severities', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add, name: 'capture');
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.writeln('captured stdout');
          stderr.writeln('captured stderr');
        });
      });

      expect(records, hasLength(2));
      expect(records[0].message, 'captured stdout');
      expect(records[0].level, Level.info);
      expect(records[0].name, 'capture');
      expect(records[0].attrs, {
        'logsmith': {
          'capture': {'source': 'stdout'},
        },
      });
      expect(records[1].message, 'captured stderr');
      expect(records[1].level, Level.warning);
      expect(records[1].attrs, {
        'logsmith': {
          'capture': {'source': 'stderr'},
        },
      });
      expect(out.chunks, isEmpty);
      expect(err.chunks, isEmpty);
    });

    test('uses configurable per-stream severities', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(
          destination,
          () {
            stdout.writeln('out');
            stderr.writeln('err');
          },
          stdoutSeverity: Level.debug,
          stderrSeverity: Level.error,
        );
      });

      expect(records.map((record) => record.level), [Level.debug, Level.error]);
    });

    test('captures at write/chunk granularity with no line buffering', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.write('partial');
          stdout.write(' line');
          stdout.writeAll(['a', 'b'], ',');
          stdout.writeAll([1, 2], '-');
          stdout.writeCharCode(65);
          stdout.add(utf8.encode('bytes'));
          stdout.writeln();
          stdout.writeln('done');
        });
      });

      expect(_messages(records), [
        'partial',
        ' line',
        'a,b',
        '1-2',
        'A',
        'bytes',
        '',
        'done',
      ]);
      expect(
        records.map((record) => record.attrs),
        everyElement({
          'logsmith': {
            'capture': {'source': 'stdout'},
          },
        }),
      );
      expect(out.chunks, isEmpty);
    });

    test(
      'zero-length raw writes are no-ops and blank writes are empty',
      () async {
        final records = <Record>[];
        final destination = CallbackLogger(records.add);
        final out = _RecordingStdout();
        final err = _RecordingStdout();

        await _withRecordingStreams(out, err, () {
          return StdioCapture.run(destination, () async {
            stdout.add(const []);
            await stdout.addStream(const Stream<List<int>>.empty());
            stdout.write('');
            stdout.writeAll(const []);
            stdout.writeAll(const ['', '']);
            stdout.writeln();
          });
        });

        expect(_messages(records), ['']);
      },
    );

    test('preserves content and removes only writeln-supplied terminators', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.writeln('line one\nline two');
          stdout.write('caller terminator\n');
          stdout.writeln('  leading and trailing  ');
          stdout.writeln('\x1B[31mred\x1B[0m');
          stdout.writeln('tab\tand\u0000nul');
          stdout.writeln('caller\r\n');
        });
      });

      expect(_messages(records), [
        'line one\nline two',
        'caller terminator\n',
        '  leading and trailing  ',
        '\x1B[31mred\x1B[0m',
        'tab\tand\u0000nul',
        'caller\r\n',
      ]);
    });

    test('reconstructs split multibyte characters incrementally', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          // "Hé!" split across chunks.
          stdout.add([0x48, 0xC3]);
          stdout.add([0xA9, 0x21]);
          // U+1F600 split across three chunks.
          stdout.add([0xF0, 0x9F]);
          stdout.add([0x98]);
          stdout.add([0x80, 0x2E]);
        });
      });

      expect(_messages(records), ['H', 'é!', '😀.']);
    });

    test('uses replacement behavior for malformed and incomplete bytes', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () async {
          stdout.add([0xFF, 0x41]);
          stdout.add([0xC3, 0x28]);
          stdout.add([0xE2, 0x82]);
          await stdout.close();
        });
      });

      expect(_messages(records), ['\uFFFDA', '\uFFFD(', '\uFFFD']);
    });

    test('encoding changes reset incremental decoder state', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.add([0xC3]);
          stdout.encoding = latin1;
          stdout.add([0xE9]);
          stdout.encoding = ascii;
          stdout.add([0xFF]);
        });
      });

      expect(_messages(records), ['é', '\uFFFD']);
    });

    test(
      'string writes and byte additions funnel through equal conversion',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add);
        final out = _RecordingStdout();
        final err = _RecordingStdout();

        _withRecordingStreams(out, err, () {
          StdioCapture.run(destination, () {
            stdout.encoding = latin1;
            stdout.write('é');
            stdout.add(latin1.encode('é'));
            stdout.writeln('é');
          });
        });

        expect(_messages(records), ['é', 'é', 'é']);
      },
    );

    test('unencodable string writes fail like a real Stdout write', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.encoding = ascii;
          expect(() => stdout.write('é'), throwsArgumentError);
        });
      });

      expect(records, isEmpty);
    });

    test('delegates capability getters to the parent stream', () {
      final destination = CallbackLogger((_) {});
      final out = _RecordingStdout()
        ..hasTerminal = false
        ..terminalColumns = 77
        ..terminalLines = 21
        ..supportsAnsiEscapes = false;
      final err = _RecordingStdout()
        ..hasTerminal = true
        ..terminalColumns = 88
        ..terminalLines = 33
        ..supportsAnsiEscapes = true;

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          expect(stdout.hasTerminal, isFalse);
          expect(stdout.terminalColumns, 77);
          expect(stdout.terminalLines, 21);
          expect(stdout.supportsAnsiEscapes, isFalse);
          expect(stderr.hasTerminal, isTrue);
          expect(stderr.terminalColumns, 88);
          expect(stderr.terminalLines, 33);
          expect(stderr.supportsAnsiEscapes, isTrue);
        });
      });
    });

    test('keeps encoding and lineTerminator state like a real Stdout', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          expect(stdout.encoding, utf8);
          expect(stdout.lineTerminator, '\n');
          expect(stderr.lineTerminator, '\n');

          stdout.encoding = latin1;
          stdout.lineTerminator = '\r\n';
          expect(stdout.encoding, latin1);
          expect(stdout.lineTerminator, '\r\n');
          expect(stderr.encoding, utf8);
          expect(stderr.lineTerminator, '\n');

          expect(() => stdout.lineTerminator = '\r', throwsArgumentError);
          expect(stdout.lineTerminator, '\r\n');
        });
      });

      expect(records, isEmpty);
    });

    test('translates line terminators like a real Stdout', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.lineTerminator = '\r\n';
          stdout.writeln('a\nb');
          stdout.write('c\nd');
          stdout.add(utf8.encode('e\nf'));
          stdout.write('g\r\nh');
          // CR tracking spans calls, matching the standard sink.
          stdout.write('ends with cr\r');
          stdout.write('\nnext');
        });
      });

      expect(_messages(records), [
        'a\r\nb',
        'c\r\nd',
        'e\nf',
        'g\r\nh',
        'ends with cr\r',
        '\nnext',
      ]);
    });

    test('nonBlocking exposes an equivalent capture view', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          expect(stdout.nonBlocking, same(stdout.nonBlocking));
          stdout.lineTerminator = '\r\n';
          stdout.encoding = latin1;
          stdout.nonBlocking.writeln('a\nb');
          stdout.nonBlocking.write('é');
          stdout.nonBlocking.add(utf8.encode(' bytes'));
        });
      });

      expect(_messages(records), ['a\nb', 'é', ' bytes']);
      expect(
        records.map((record) => record.attrs),
        everyElement({
          'logsmith': {
            'capture': {'source': 'stdout'},
          },
        }),
      );
      expect(out.chunks, isEmpty);
    });

    test('flush, close, and done are local to the fake wrapper', () async {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final errors = <Object>[];

      await _withRecordingStreams(out, err, () {
        return StdioCapture.run(destination, () async {
          await stdout.flush();
          final observed = stdout.done.then<void>(
            (_) {},
            onError: (Object error) {
              errors.add(error);
            },
          );
          stdout.addError(StateError('sink error'));
          await expectLater(stdout.close(), throwsStateError);
          await observed;
          await expectLater(stdout.close(), throwsStateError);
          await expectLater(stdout.done, throwsStateError);
        });
      });

      expect(errors, [isA<StateError>()]);
      expect(out.flushes, 0);
      expect(out.closes, 0);
      expect(out.errors, isEmpty);
      expect(out.chunks, isEmpty);
    });

    test('rejects writes after close and while addStream is bound', () async {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      await _withRecordingStreams(out, err, () {
        return StdioCapture.run(destination, () async {
          final controller = StreamController<List<int>>();
          final pending = stdout.addStream(controller.stream);
          expect(() => stdout.writeln('bound'), throwsStateError);
          expect(() => stdout.add(const [1]), throwsStateError);
          expect(() => stdout.flush(), throwsStateError);
          expect(
            () => stdout.addStream(const Stream<List<int>>.empty()),
            throwsStateError,
          );
          controller.add(utf8.encode('streamed'));
          await controller.close();
          await pending;

          await stdout.close();
          expect(() => stdout.writeln('closed'), throwsStateError);
          expect(() => stdout.add(const [1]), throwsStateError);
          expect(
            () => stdout.addStream(const Stream<List<int>>.empty()),
            throwsStateError,
          );
        });
      });

      expect(_messages(records), ['streamed']);
    });

    test('addStream captures chunks and propagates stream errors', () async {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      await _withRecordingStreams(out, err, () {
        return StdioCapture.run(destination, () async {
          final controller = StreamController<List<int>>();
          final pending = stdout.addStream(controller.stream);
          controller.add(utf8.encode('one'));
          controller.add(utf8.encode('two'));
          controller.addError(StateError('stream failed'));
          controller.add(utf8.encode('ignored'));
          await controller.close();
          await expectLater(pending, throwsStateError);
        });
      });

      expect(_messages(records), ['one', 'two']);
    });

    test(
      'tee converts first and then forwards original bytes to the parent',
      () {
        final records = <Record>[];
        final events = <String>[];
        final out = _RecordingStdout();
        final err = _RecordingStdout();
        final destination = CallbackLogger((record) {
          records.add(record);
          // Conversion runs before the raw bytes reach the parent stream.
          events.add('record:${record.message}:parent=${out.text.length}');
        });

        _withRecordingStreams(out, err, () {
          StdioCapture.run(destination, () {
            stdout.writeln('hello');
            stderr.write('problem');
            stdout.add(utf8.encode('raw'));
          }, tee: true);
        });

        expect(_messages(records), ['hello', 'problem', 'raw']);
        expect(out.text, 'hello\nraw');
        expect(err.text, 'problem');
        expect(events, [
          'record:hello:parent=0',
          'record:problem:parent=6',
          'record:raw:parent=6',
        ]);
      },
    );

    test('nested scopes are innermost-wins with outer capture resuming', () {
      final outerRecords = <Record>[];
      final innerRecords = <Record>[];
      final outerDestination = CallbackLogger(outerRecords.add);
      final innerDestination = CallbackLogger(innerRecords.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(outerDestination, () {
          stdout.writeln('outer before');
          StdioCapture.run(innerDestination, () {
            stdout.writeln('inner only');
            stderr.writeln('inner err');
          });
          stdout.writeln('outer after');
        });
      });

      expect(_messages(outerRecords), ['outer before', 'outer after']);
      expect(_messages(innerRecords), ['inner only', 'inner err']);
      expect(out.chunks, isEmpty);
      expect(err.chunks, isEmpty);
    });

    test('nested tee deliberately chains output into the outer scope', () {
      final outerRecords = <Record>[];
      final innerRecords = <Record>[];
      final outerDestination = CallbackLogger(outerRecords.add);
      final innerDestination = CallbackLogger(innerRecords.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(outerDestination, () {
          StdioCapture.run(
            innerDestination,
            () {
              stdout.writeln('chained');
            },
            stdoutSeverity: Level.error,
            tee: true,
          );
          stdout.writeln('outer only');
        });
      });

      expect(innerRecords.single.message, 'chained');
      expect(innerRecords.single.level, Level.error);
      // The inner tee forwards the raw bytes (including the writeln
      // terminator) to the outer stream, so the outer scope captures them as a
      // raw byte chunk.
      expect(_messages(outerRecords), ['chained\n', 'outer only']);
      expect(outerRecords.first.level, Level.info);
      expect(out.chunks, isEmpty);
    });

    test(
      'captured records are ordinary records for destination derivation',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add)
            .withAttrs({'component': 'legacy'});
        final out = _RecordingStdout();
        final err = _RecordingStdout();

        _withRecordingStreams(out, err, () {
          StdioCapture.run(destination, () {
            stdout.writeln('derived');
          });
        });

        expect(records.single.attrs, {
          'component': 'legacy',
          'logsmith': {
            'capture': {'source': 'stdout'},
          },
        });
      },
    );

    test('grouped destination keeps the capture payload top-level', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add)
          .withGroup('legacy')
          .withAttrs({'component': 'old'});
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.writeln('grouped');
        });
      });

      expect(records.single.attrs, {
        'legacy': {'component': 'old'},
        'logsmith': {
          'capture': {'source': 'stdout'},
        },
      });
    });

    test('destination output is recursion-protected and forwarded', () {
      final records = <Record>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final destination = CallbackLogger((record) {
        records.add(record);
        stdout.writeln('echo:${record.message}');
        stderr.writeln('err echo');
      });

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.writeln('input');
        });
      });

      expect(_messages(records), ['input']);
      expect(out.text, 'echo:input\n');
      expect(err.text, 'err echo\n');
    });

    test('recursion guard is shared across nested capture scopes', () {
      final outerRecords = <Record>[];
      final innerRecords = <Record>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final outerDestination = CallbackLogger(outerRecords.add);
      final innerDestination = CallbackLogger((record) {
        innerRecords.add(record);
        stdout.writeln('inner echo');
      });

      _withRecordingStreams(out, err, () {
        StdioCapture.run(outerDestination, () {
          StdioCapture.run(innerDestination, () {
            stdout.writeln('input');
          });
        });
      });

      expect(outerRecords, isEmpty);
      expect(_messages(innerRecords), ['input']);
      expect(out.text, 'inner echo\n');
    });

    test('destination failures are contained, observed, and still teed', () {
      final errors = <Object>[];
      final stacks = <StackTrace>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final destination = _ThrowingLogger(StateError('destination down'));

      _withRecordingStreams(out, err, () {
        StdioCapture.run(
          destination,
          () {
            stdout.writeln('teed');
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
      expect(out.text, 'teed\n');
    });

    test('conversion failures are contained and still teed', () {
      final errors = <Object>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final destination = CallbackLogger((_) {});

      _withRecordingStreams(out, err, () {
        StdioCapture.run(
          destination,
          () {
            stdout.encoding = const _ThrowingDecodeEncoding();
            stdout.writeln('payload');
          },
          tee: true,
          onError: (error, stackTrace) {
            errors.add(error);
          },
        );
      });

      expect(errors, [isA<FormatException>()]);
      expect(out.text, 'payload\n');
    });

    test('error hook output is guarded from recapture', () {
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final destination = _ThrowingLogger(StateError('destination down'));

      _withRecordingStreams(out, err, () {
        StdioCapture.run(
          destination,
          () {
            stdout.writeln('line');
          },
          onError: (error, stackTrace) {
            stdout.writeln('hook saw $error');
          },
        );
      });

      expect(out.text, 'hook saw Bad state: destination down\n');
    });

    test('onError hook failures are contained as guarded diagnostics', () {
      final diagnostics = StringBuffer();
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final destination = _ThrowingLogger(StateError('destination down'));

      expect(() {
        _withRecordingStreams(out, err, () {
          runWithAdapterDiagnosticSink(
            diagnosticSink: diagnostics,
            body: () => StdioCapture.run(
              destination,
              () {
                stdout.writeln('line');
              },
              onError: (error, stackTrace) {
                throw StateError('hook failed');
              },
            ),
          );
        });
      }, returnsNormally);

      final text = diagnostics.toString();
      expect(text, contains('logsmith: capture failed'));
      expect(text, contains('destination down'));
      expect(text, contains('onError hook failed'));
      expect(text, contains('hook failed'));
    });

    test('without onError, destination failures use guarded diagnostics', () {
      final diagnostics = StringBuffer();
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final destination = _ThrowingLogger(StateError('destination down'));

      expect(() {
        _withRecordingStreams(out, err, () {
          runWithAdapterDiagnosticSink(
            diagnosticSink: diagnostics,
            body: () => StdioCapture.run(destination, () {
              stdout.writeln('line');
            }),
          );
        });
      }, returnsNormally);

      expect(
        diagnostics.toString(),
        contains('logsmith: capture failed: Bad state: destination down'),
      );
    });

    test('fallback diagnostics use the guarded parent stderr path', () {
      final records = <Record>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final destination = _ThrowingLogger(StateError('destination down'));

      _withRecordingStreams(out, err, () {
        StdioCapture.run(destination, () {
          stdout.writeln('line');
        });
      });

      // The fallback diagnostic is written through fake stderr while the guard
      // is active, so it is forwarded to the parent stream and never
      // recaptured. The throwing destination records nothing.
      expect(records, isEmpty);
      expect(err.text, contains('logsmith: capture failed'));
      expect(err.text, contains('destination down'));
    });

    test('captures async zone work and returns the body result', () async {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      final syncResult = _withRecordingStreams(out, err, () {
        return StdioCapture.run(destination, () {
          stdout.write('sync');
          return 42;
        });
      });
      expect(syncResult, 42);

      final futureResult = await _withRecordingStreams(out, err, () {
        return StdioCapture.run(destination, () async {
          stdout.writeln('before await');
          await Future<void>.delayed(Duration.zero);
          stderr.writeln('after await');
          scheduleMicrotask(() => stdout.writeln('microtask'));
          await Future<void>.delayed(Duration.zero);
          return 'done';
        });
      });
      expect(futureResult, 'done');
      expect(_messages(records), [
        'sync',
        'before await',
        'after await',
        'microtask',
      ]);
    });

    test('body errors propagate normally in sync and async bodies', () {
      final destination = CallbackLogger((_) {});
      final out = _RecordingStdout();
      final err = _RecordingStdout();

      _withRecordingStreams(out, err, () {
        expect(
          () => StdioCapture.run(
            destination,
            () => throw StateError('sync body failed'),
          ),
          throwsStateError,
        );
        expect(
          StdioCapture.run(destination, () async {
            await Future<void>.delayed(Duration.zero);
            throw StateError('async body failed');
          }),
          throwsStateError,
        );
      });
    });

    test(
      'split construction keeps pre-built streams and captures new ones',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add);
        final out = _RecordingStdout();
        final err = _RecordingStdout();

        _withRecordingStreams(out, err, () {
          final preBuilt = _StdoutHolder('pre-built');
          late _StdoutHolder builtInside;
          late Stdout streamInside;

          StdioCapture.run(destination, () {
            streamInside = stdout;
            builtInside = _StdoutHolder('inside');
            preBuilt.writeln('goes to parent');
            builtInside.writeln('captured');
          });

          expect(streamInside, isNot(same(out)));
          expect(preBuilt.stream, same(out));
          expect(builtInside.stream, same(streamInside));
        });

        expect(_messages(records), ['captured']);
        expect(out.text, 'goes to parent\n');
      },
    );

    test('preserves outer dart:io overrides for other planes', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final realFile = File('stdio_capture_override_probe.txt');
      final stdinBefore = stdin;
      final directoryBefore = Directory.current.path;

      _withRecordingStreams(out, err, () {
        IOOverrides.runZoned(() {
          StdioCapture.run(destination, () {
            expect(identical(stdin, stdinBefore), isTrue);
            expect(identical(File('ignored'), realFile), isTrue);
            expect(Directory.current.path, directoryBefore);
            stdout.writeln('captured');
          });
        }, createFile: (_) => realFile);
      });

      expect(_messages(records), ['captured']);
      expect(out.chunks, isEmpty);
    });
  });

  group('EnvironmentCapture', () {
    test(
      'captures print and stdio in one scope with per-source severities',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add);
        final out = _RecordingStdout();
        final err = _RecordingStdout();
        final originalPrint = <String>[];

        _withRecordingPrint(originalPrint, () {
          _withRecordingStreams(out, err, () {
            EnvironmentCapture.run(
              destination,
              () {
                print('captured print');
                stdout.writeln('captured stdout');
                stderr.writeln('captured stderr');
              },
              printSeverity: Level.debug,
              stdoutSeverity: Level.info,
              stderrSeverity: Level.error,
            );
          });
        });

        expect(_messages(records), [
          'captured print',
          'captured stdout',
          'captured stderr',
        ]);
        expect(records.map((record) => record.level), [
          Level.debug,
          Level.info,
          Level.error,
        ]);
        expect(records.map((record) => record.attrs), [
          {
            'logsmith': {
              'capture': {'source': 'print'},
            },
          },
          {
            'logsmith': {
              'capture': {'source': 'stdout'},
            },
          },
          {
            'logsmith': {
              'capture': {'source': 'stderr'},
            },
          },
        ]);
        expect(originalPrint, isEmpty);
        expect(out.chunks, isEmpty);
        expect(err.chunks, isEmpty);
      },
    );

    test('tee forwards print and stdio to their parent paths', () {
      final records = <Record>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final originalPrint = <String>[];
      final destination = CallbackLogger(records.add);

      _withRecordingPrint(originalPrint, () {
        _withRecordingStreams(out, err, () {
          EnvironmentCapture.run(destination, () {
            print('p');
            stdout.writeln('o');
            stderr.writeln('e');
          }, tee: true);
        });
      });

      expect(_messages(records), ['p', 'o', 'e']);
      expect(originalPrint, ['p']);
      expect(out.text, 'o\n');
      expect(err.text, 'e\n');
    });

    test('shares one recursion guard across print and stdio planes', () {
      final records = <Record>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final originalPrint = <String>[];
      final destination = CallbackLogger((record) {
        records.add(record);
        print('print echo:${record.message}');
        stdout.writeln('stdout echo:${record.message}');
      });

      _withRecordingPrint(originalPrint, () {
        _withRecordingStreams(out, err, () {
          EnvironmentCapture.run(destination, () {
            print('input');
            stdout.writeln('input');
          });
        });
      });

      expect(_messages(records), ['input', 'input']);
      expect(originalPrint, ['print echo:input', 'print echo:input']);
      expect(out.text, 'stdout echo:input\nstdout echo:input\n');
    });

    test('nests with PrintCapture and StdioCapture using innermost-wins', () {
      final records = <Record>[];
      final nestedRecords = <Record>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final originalPrint = <String>[];
      final destination = CallbackLogger(records.add);
      final nestedDestination = CallbackLogger(nestedRecords.add);

      _withRecordingPrint(originalPrint, () {
        _withRecordingStreams(out, err, () {
          EnvironmentCapture.run(destination, () {
            print('outer print');
            stdout.writeln('outer stdout');
            PrintCapture.run(nestedDestination, () {
              print('inner print');
              stdout.writeln('inner stdout still outer');
            });
            StdioCapture.run(nestedDestination, () {
              print('inner stdio print still outer');
              stdout.writeln('inner stdout');
            });
          });
        });
      });

      expect(_messages(records), [
        'outer print',
        'outer stdout',
        'inner stdout still outer',
        'inner stdio print still outer',
      ]);
      expect(_messages(nestedRecords), ['inner print', 'inner stdout']);
      expect(originalPrint, isEmpty);
      expect(out.chunks, isEmpty);
    });

    test('contains failures and observes them through the error hook', () {
      final errors = <Object>[];
      final out = _RecordingStdout();
      final err = _RecordingStdout();
      final originalPrint = <String>[];
      final destination = _ThrowingLogger(StateError('destination down'));

      _withRecordingPrint(originalPrint, () {
        _withRecordingStreams(out, err, () {
          expect(() {
            EnvironmentCapture.run(
              destination,
              () {
                print('p');
                stdout.writeln('o');
                stderr.writeln('e');
              },
              onError: (error, stackTrace) {
                errors.add(error);
              },
            );
          }, returnsNormally);
        });
      });

      expect(errors, hasLength(3));
      expect(originalPrint, isEmpty);
      expect(out.chunks, isEmpty);
      expect(err.chunks, isEmpty);
    });
  });
}
