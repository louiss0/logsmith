import 'dart:math';

const sentences = [
  'The deployment completed successfully across all regions.',
  'Health checks confirmed that every replica is ready for traffic.',
  'A background worker picked up the next batch of pending requests.',
  'The cache is warm and response times are back within budget.',
  'An upstream timeout triggered a retry with exponential backoff.',
  'The service preserved the request context throughout the operation.',
  'Operators can inspect the structured attributes for more details.',
  'The audit stream recorded the change before acknowledging completion.',
  'No customer requests were dropped while the connection pool restarted.',
  'The next scheduled checkpoint will verify the final record count.',
  'A gradual rollout keeps the previous version available for rollback.',
  'Metrics show a steady recovery after the new configuration was applied.',
];

String borderMessage(Random random, int paragraphs) {
  if (paragraphs == 0) return sentences[random.nextInt(sentences.length)];
  return List.generate(paragraphs, (_) {
    final choices = sentences.toList()..shuffle(random);
    final text = choices.take(2 + random.nextInt(3)).join(' ');
    final lines = <String>[];
    var line = '';
    for (final word in text.split(' ')) {
      if (line.isNotEmpty && line.length + word.length + 1 > 64) {
        lines.add(line);
        line = '';
      }
      line = line.isEmpty ? word : '$line $word';
    }
    if (line.isNotEmpty) lines.add(line);
    return lines.join('\n');
  }).join('\n\n');
}

List<int> borderSizes(Random random, int count) {
  final sizes = List.generate(count, (index) => index % 6);
  sizes.shuffle(random);
  return sizes;
}
