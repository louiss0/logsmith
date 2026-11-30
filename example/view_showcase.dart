import 'dart:convert';
import 'dart:io';

import 'showcase/generated/index.dart';

Future<void> main(List<String> args) async {
  const sections = [
    'json',
    'toml',
    'yaml',
    'mace',
    'borders',
    'kinds',
    'levels',
    'errors',
  ];
  var seconds = 10.0;
  String? section;
  for (final arg in args) {
    if (arg == '--help' || arg == '-h') {
      stdout.writeln(
        'Usage: dart run example/view_showcase.dart '
        '[${sections.join('|')}] [--seconds=10]',
      );
      stdout.writeln(
        'Runs each generated Dart example once, then exits. Ctrl+C stops.',
      );
      return;
    }
    if (arg.startsWith('--seconds=')) {
      seconds = double.tryParse(arg.substring('--seconds='.length)) ?? -1;
    } else if (sections.contains(arg) && section == null) {
      section = arg;
    } else {
      stderr.writeln('Unknown argument: $arg. Use --help for usage.');
      exitCode = 64;
      return;
    }
  }
  if (!seconds.isFinite || seconds <= 0 || seconds > 86400) {
    stderr.writeln('--seconds must be greater than 0 and at most 86400.');
    exitCode = 64;
    return;
  }

  stdout.encoding = utf8;
  final names = [
    for (final name in section == null ? sections : [section])
      ...generatedExamples.keys.where((key) => key.startsWith('$name/')),
  ];
  if (names.isEmpty) {
    stderr.writeln(
      'No generated examples found. Run: dart run example/showcase.dart',
    );
    exitCode = 1;
    return;
  }

  final delay = Duration(milliseconds: (seconds * 1000).round());
  for (var index = 0; index < names.length; index++) {
    final name = names[index];
    stdout.write('\x1b[0m\x1b[2J\x1b[H');
    stdout.writeln(
      '[${index + 1}/${names.length}] $name '
      '— ${seconds}s — Ctrl+C to stop\n',
    );
    generatedExamples[name]!();
    await stdout.flush();
    await Future<void>.delayed(delay);
  }
  stdout.writeln('\x1b[0mFinished: ${names.length} examples.');
}
