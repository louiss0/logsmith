import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:logsmith/logsmith.dart';

import 'border_content.dart';
import 'samples.dart';

final previewRoot = File.fromUri(Platform.script.resolve('showcase.dart'))
    .parent
    .uri
    .resolve('showcase/previews/');

Future<int> generatePreviews(Directory root) async {
  var count = 0;
  Future<void> save(String section, String name, String content) async {
    final directory = Directory.fromUri(root.uri.resolve('$section/'));
    await directory.create(recursive: true);
    await File.fromUri(directory.uri.resolve('$name.ansi'))
        .writeAsString('${content.trimRight()}\n', encoding: utf8);
    count++;
  }

  await ColorPolicy.run(const ColorPolicy(forceColor: true), () async {
    final formats = <String, String Function(Record)>{
      'json': (r) => emitter.json(r, indent: 2),
      'toml': emitter.toml,
      'yaml': emitter.yaml,
    };
    for (final format in formats.entries) {
      for (final theme in Themes.all) {
        final content = StringBuffer()
          ..writeln('${format.key.toUpperCase()} / ${theme.name}')
          ..writeln(
            'Variant: ${theme.variant.name}; paired with: ${theme.pair}',
          )
          ..writeln(
            'Theme applies to the preview; structured data is unstyled.',
          )
          ..writeln()
          ..writeln(badges(theme))
          ..writeln(emitter.text(sample(), theme: theme))
          ..writeln('\n--- ${format.key.toUpperCase()} data ---')
          ..writeln(format.value(sample()));
        await save(format.key, theme.name, content.toString());
      }
    }
    final random = Random();
    final sizes = borderSizes(random, BorderTheme.values.length);
    var borderIndex = 0;
    for (final border in BorderTheme.values) {
      final paragraphs = sizes[borderIndex++];
      final length = paragraphs == 0
          ? 'one sentence'
          : '$paragraphs paragraphs';
      final message = borderMessage(random, paragraphs);
      final theme = Theme(name: border.name, borderTheme: border);
      await save(
        'borders',
        border.name,
        '${border.name} / $length / heading: ${border.headingPlacement.name}\n\n'
            '${emitter.text(sample(message: message), theme: theme)}\n',
      );
    }
    for (final kind in LoggerKind.values) {
      await save(
        'kinds',
        kind.name,
        '${kind.name}\n\n${emitter.text(sample(kind: kind))}\n',
      );
    }
    await save(
      'levels',
      'all',
      levels
          .map(
            (level) =>
                emitter.text(sample(level: level, kind: LoggerKind.singleLine)),
          )
          .join('\n'),
    );
    await save(
      'errors',
      'stack-trace',
      emitter.text(
        Record(
          time: time,
          name: 'billing',
          level: Level.error,
          kind: LoggerKind.boxed,
          message: 'Payment failed\nRetry scheduled',
          caller: 'billing.dart:42:7',
          error: StateError('Upstream unavailable'),
          stackTrace: StackTrace.fromString(
            '#0 charge (billing.dart:42:7)\n#1 checkout (checkout.dart:18:3)',
          ),
          attrs: {'request_id': 'req-42', 'retry': true},
        ),
      ),
    );
  });
  return count;
}
