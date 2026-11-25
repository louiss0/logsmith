import 'package:logsmith/logsmith.dart';

void main() {
  info('hello from logsmith');
  final log = Logger.singleLine(name: 'example');
  log.warning('structured', attrs: {'amount': 19.99});
}
