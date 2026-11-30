import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

Record maceSample(LoggerKind kind) => Record(
  time: DateTime.utc(2026),
  level: Level.warning,
  message: 'retrying upstream',
  name: 'svc',
  attrs: {
    'attempt': 3,
    'backoff_ms': 250.0,
    'err': {'kind': 'io', 'detail': 'connection reset'},
    'tags': ['http', 'upstream'],
  },
  kind: kind,
);

void main() {
  const emitter = Emitter();

  test('singleLine emits one compact Mace document with sorted keys', () {
    expect(
      emitter.mace(maceSample(LoggerKind.singleLine)),
      '{ attrs: { attempt: 3, backoff_ms: 250.0, err: { detail: '
      '"connection reset", kind: "io" }, tags: ["http", "upstream"] }, '
      'level: "WARN", message: "retrying upstream", name: "svc", '
      'time: "2026-01-01T00:00:00.000Z" }',
    );
  });

  for (final kind in [LoggerKind.multiline, LoggerKind.boxed]) {
    test('$kind emits canonical 2-space print, no trailing comma', () {
      expect(
        emitter.mace(maceSample(kind)),
        '{\n'
        '  attrs: {\n'
        '    attempt: 3,\n'
        '    backoff_ms: 250.0,\n'
        '    err: {\n'
        '      detail: "connection reset",\n'
        '      kind: "io"\n'
        '    },\n'
        '    tags: ["http", "upstream"]\n'
        '  },\n'
        '  level: "WARN",\n'
        '  message: "retrying upstream",\n'
        '  name: "svc",\n'
        '  time: "2026-01-01T00:00:00.000Z"\n'
        '}',
      );
    });
  }

  test('multiline strings use """ block form only for multiline kinds', () {
    final base = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'hello\nworld',
      attrs: const {},
      kind: LoggerKind.singleLine,
    );
    expect(emitter.mace(base), contains(r'message: "hello\nworld"'));

    final multi = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'hello\nworld',
      kind: LoggerKind.multiline,
    );
    expect(emitter.mace(multi), contains('message: """hello\nworld"""'));
  });

  test(r'$( interpolation hazard is escaped as $(', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: r'cost: $(x) done',
      kind: LoggerKind.singleLine,
    );
    expect(emitter.mace(record), contains('message: "cost: \\u0024(x) done"'));
    // A safe $ not followed by ( stays literal.
    final safe = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: r'price $5',
      kind: LoggerKind.singleLine,
    );
    expect(emitter.mace(safe), contains(r'message: "price $5"'));
  });

  test('string escapes follow the Mace escape set', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'a"b\\c\td\re\x01f',
      kind: LoggerKind.singleLine,
    );
    expect(
      emitter.mace(record),
      contains(
        r'message: "a\"b\\c\td\re'
        '\\u0001f"',
      ),
    );
  });

  test('null attrs are omitted; nulls inside lists are dropped', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'ok',
      attrs: {
        'gone': null,
        'keep': 'yes',
        'list': [1, null, 2],
      },
      kind: LoggerKind.singleLine,
    );
    final out = emitter.mace(record);
    expect(out, isNot(contains('gone')));
    expect(out, contains('keep: "yes"'));
    expect(out, contains('list: [1, 2]'));
  });

  test('empty nested maps are omitted; empty attrs container dropped', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'ok',
      attrs: {
        'empty': <String, Object?>{},
        'nested': {'deep': <String, Object?>{}},
      },
      kind: LoggerKind.singleLine,
    );
    final out = emitter.mace(record);
    expect(out, isNot(contains('attrs')));
    expect(out, isNot(contains('empty')));
    expect(out, isNot(contains('nested')));
  });

  test('keys are sanitized to letter-led identifiers; collisions resolved', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'ok',
      attrs: {
        'user.id': 1, // '.' is not an identifier char
        'user id': 2, // sanitizes to the same name → suffix
        '1st': 3, // must not lead with a digit
        '_private': 4, // leading underscore is invalid
        'record': 5, // reserved word
        'http-status': 6, // hyphen mid-name is legal
      },
      kind: LoggerKind.singleLine,
    );
    final out = emitter.mace(record);
    expect(out, contains('user_id: 1'));
    expect(out, contains('user_id_2: 2'));
    expect(out, contains('k_1st: 3'));
    expect(out, contains('private: 4'));
    expect(out, contains('record_: 5'));
    expect(out, contains('http-status: 6'));
  });

  test('non-finite numbers fall back to strings', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'ok',
      attrs: {
        'nan': double.nan,
        'inf': double.infinity,
        'ninf': double.negativeInfinity,
      },
      kind: LoggerKind.singleLine,
    );
    final out = emitter.mace(record);
    expect(out, contains('nan: "NaN"'));
    expect(out, contains('inf: "Infinity"'));
    expect(out, contains('ninf: "-Infinity"'));
  });

  test(
    'floats always keep a fractional part; exponents expand fixed-point',
    () {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'ok',
        attrs: {'whole': 1.0, 'tiny': 1.5e-7, 'big': 1e21, 'neg': -2.5},
        kind: LoggerKind.singleLine,
      );
      final out = emitter.mace(record);
      expect(out, contains('whole: 1.0'));
      expect(out, contains('tiny: 0.00000015'));
      expect(out, contains('big: 1000000000000000000000.0'));
      expect(out, contains('neg: -2.5'));
    },
  );

  test('Mace encoder supports all logger kinds', () {
    expect(MaceRecordEncoder.supportedKinds, LoggerKind.values.toSet());
    // Each emitted record is one complete Mace document (Mace-lines framing).
    final out = emitter.mace(maceSample(LoggerKind.singleLine));
    expect(out.trim().startsWith('{'), isTrue);
    expect(out.trim().endsWith('}'), isTrue);
  });
}
