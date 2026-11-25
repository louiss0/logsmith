import 'dart:math';

import 'package:test/test.dart';

import '../example/showcase/border_content.dart';

void main() {
  test('border sizes cover a sentence and one through five paragraphs', () {
    final sizes = borderSizes(Random(42), 25);
    expect(sizes, hasLength(25));
    expect(sizes.toSet(), {0, 1, 2, 3, 4, 5});
    expect(sizes, isNot(orderedEquals(List.generate(25, (i) => i % 6))));
  });

  test('border messages have the requested paragraphs and bounded lines', () {
    final random = Random(42);
    final sentence = borderMessage(random, 0);
    expect(sentence, isNot(contains('\n')));
    expect(sentence.split('.').where((part) => part.isNotEmpty), hasLength(1));
    for (var count = 1; count <= 5; count++) {
      final message = borderMessage(random, count);
      expect(message.split('\n\n'), hasLength(count));
      expect(message.split('\n').every((line) => line.length <= 64), isTrue);
    }
  });
}
