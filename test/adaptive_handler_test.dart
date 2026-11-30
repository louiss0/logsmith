import 'dart:async';
import 'dart:convert';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

class TerminalBufferSink implements StringSink, TerminalCapabilities {
  final buffer = StringBuffer();

  @override
  bool get isTerminal => true;

  @override
  bool get supportsAnsiEscapes => true;

  void clear() => buffer.clear();

  @override
  void write(Object? obj) => buffer.write(obj);

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      buffer.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => buffer.writeCharCode(charCode);

  @override
  void writeln([Object? obj = '']) => buffer.writeln(obj);
}

const darkTheme = Theme(
  name: 'test-dark',
  variant: ThemeVariant.dark,
  message: Style(fg: Color.ansi(1)),
  emphasized: Style(),
);
const lightTheme = Theme(
  name: 'test-light',
  variant: ThemeVariant.light,
  message: Style(fg: Color.ansi(2)),
  emphasized: Style(),
);
const pair = ThemePair(dark: darkTheme, light: lightTheme);

Record testRecord(String message, [Level level = Level.info]) => Record(
  time: DateTime.utc(2026),
  level: level,
  message: message,
  kind: LoggerKind.singleLine,
);

({Handler handler, TerminalBufferSink sink, StreamController<List<int>> input})
adaptiveFixture({
  Duration probeTimeout = const Duration(milliseconds: 50),
  int bufferCapacity = 256,
  Map<String, String>? environment,
  SinkErrorHandler? onSinkError,
}) {
  final sink = TerminalBufferSink();
  final input = StreamController<List<int>>();
  final handler = Handler.adaptiveText(
    pair: pair,
    probeTimeout: probeTimeout,
    bufferCapacity: bufferCapacity,
    probeInput: input.stream,
    colorEnvironment: environment ?? const {},
    policy: StreamPolicy.always(sink),
    sink: sink,
    colorPolicy: const ColorPolicy(forceColor: true),
    onSinkError: onSinkError,
  );
  sink.clear(); // Discard the OSC-11 query itself.
  return (handler: handler, sink: sink, input: input);
}

List<int> osc11(String rgb) {
  final escape = String.fromCharCode(27);
  final backslash = String.fromCharCode(92);
  return utf8.encode('$escape]11;rgb:$rgb$escape$backslash');
}

void main() {
  test(
    'buffers records until an OSC-11 response and drains them in order',
    () async {
      final fixture = adaptiveFixture();
      fixture.handler.handle(testRecord('first'));
      fixture.handler.handle(testRecord('second'));
      expect(fixture.sink.buffer.toString(), isEmpty);

      fixture.input.add(osc11('ffff/ffff/ffff'));
      await pumpEventQueue();

      final output = fixture.sink.buffer.toString();
      expect(output, contains('\x1b[32mfirst\x1b[0m'));
      expect(output, contains('\x1b[32msecond\x1b[0m'));
      expect(output.indexOf('first'), lessThan(output.indexOf('second')));
      await fixture.input.close();
    },
  );

  test('dark OSC-11 responses select the dark theme', () async {
    final fixture = adaptiveFixture();
    fixture.handler.handle(testRecord('dark'));
    fixture.input.add(osc11('0000/0000/0000'));
    await pumpEventQueue();

    expect(fixture.sink.buffer.toString(), contains('\x1b[31mdark\x1b[0m'));
    await fixture.input.close();
  });

  test('probe timeout falls back to COLORFGBG', () async {
    final fixture = adaptiveFixture(
      probeTimeout: const Duration(milliseconds: 5),
      environment: const {'COLORFGBG': '15;0'},
    );
    fixture.handler.handle(testRecord('fallback'));
    await Future<void>.delayed(const Duration(milliseconds: 25));

    expect(fixture.sink.buffer.toString(), contains('\x1b[31mfallback\x1b[0m'));
    await fixture.input.close();
  });

  test('fatal records bypass the probe and drain buffered output first', () {
    final fixture = adaptiveFixture(probeTimeout: const Duration(hours: 1));
    fixture.handler.handle(testRecord('before'));
    expect(fixture.sink.buffer.toString(), isEmpty);

    fixture.handler.handle(testRecord('crash', Level.fatal));

    final output = fixture.sink.buffer.toString();
    expect(output, contains('\x1b[31mbefore\x1b[0m'));
    expect(output, contains('\x1b[31mcrash\x1b[0m'));
    expect(output.indexOf('before'), lessThan(output.indexOf('crash')));
    fixture.input.close();
  });

  test(
    'a full probe buffer drops the oldest record and reports the drop',
    () async {
      final errors = <Object>[];
      final fixture = adaptiveFixture(
        bufferCapacity: 1,
        onSinkError: (error, _) => errors.add(error),
      );
      fixture.handler.handle(testRecord('oldest'));
      fixture.handler.handle(testRecord('newest'));
      expect(errors, hasLength(1));

      fixture.input.add(osc11('0000/0000/0000'));
      await pumpEventQueue();

      final output = fixture.sink.buffer.toString();
      expect(output, isNot(contains('oldest')));
      expect(output, contains('newest'));
      await fixture.input.close();
    },
  );

  test('nonterminal-only routing resolves immediately without probing', () {
    final sink = StringBuffer();
    final input = StreamController<List<int>>();
    final handler = Handler.adaptiveText(
      pair: pair,
      probeTimeout: const Duration(hours: 1),
      probeInput: input.stream,
      colorEnvironment: const {},
      policy: StreamPolicy.always(sink),
      sink: sink,
      colorPolicy: const ColorPolicy(forceColor: true),
    );

    handler.handle(testRecord('plain'));

    final output = sink.toString();
    expect(output, contains('[31mplain[0m'));
    expect(output, isNot(contains(']11;?')));
    input.close();
  });

  test('machine-consumer color detection suppresses the terminal probe', () {
    final sink = TerminalBufferSink();
    final input = StreamController<List<int>>();
    final handler = Handler.adaptiveText(
      pair: pair,
      probeTimeout: const Duration(hours: 1),
      probeInput: input.stream,
      colorEnvironment: const {'AI_AGENT': '1'},
      policy: StreamPolicy.always(sink),
      sink: sink,
    );

    handler.handle(testRecord('machine'));

    final output = sink.buffer.toString();
    expect(output, contains('machine'));
    expect(output, isNot(contains(']11;?')));
    expect(output, isNot(contains('[31m')));
    input.close();
  });

  test('invalid adaptive buffering configuration fails fast', () {
    expect(
      () =>
          Handler.adaptiveText(probeTimeout: const Duration(milliseconds: -1)),
      throwsArgumentError,
    );
    expect(() => Handler.adaptiveText(bufferCapacity: 0), throwsArgumentError);
  });
}
