import 'dart:io';

import 'showcase/generate.dart';

Future<void> main() async {
  final root = Directory.fromUri(generatedExampleRoot);
  final count = await generateExamples(root);
  stdout.writeln('Generated $count runnable Dart examples in ${root.path}');
  stdout.writeln('Watch all: dart run example/view_showcase.dart');
  stdout.writeln('One section: dart run example/view_showcase.dart json');
  stdout.writeln(
    'Run one directly: dart run example/showcase/generated/borders/rounded.dart',
  );
}
