import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('pins and documents the tested Riverpod 3.5.0 surface', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('riverpod: 3.5.0'));
    expect(pubspec, isNot(contains('flutter_riverpod')));
    expect(pubspec, isNot(contains('flutter:')));

    final readme = File('README.md').readAsStringSync();
    for (final phrase in [
      'riverpod: 3.5.0',
      'Riverpod 2.x is unsupported',
      'minor-version breakage risk',
      'experimental/mutation.dart',
      'ProviderContainer(observers:',
      'ProviderScope(observers:',
      'no compile-checked mutation-debug variant',
    ]) {
      expect(readme, contains(phrase), reason: 'README must document $phrase');
    }
  });
}
