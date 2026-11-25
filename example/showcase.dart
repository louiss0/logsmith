import 'dart:io';

import 'showcase/generate.dart';

Future<void> main() async {
  final root = Directory.fromUri(previewRoot);
  final count = await generatePreviews(root);
  stdout.writeln('Generated $count previews in ${root.path}');
  stdout.writeln('Watch all: dart run example/view_showcase.dart');
  stdout.writeln('One section: dart run example/view_showcase.dart json');
}
