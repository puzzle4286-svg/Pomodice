import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/platform/updater.dart';

void main() {
  test('isNewer compares versions numerically', () {
    expect(Updater.isNewer('0.3.0', '0.2.0'), isTrue);
    expect(Updater.isNewer('0.10.0', '0.9.9'), isTrue);
    expect(Updater.isNewer('1.0', '0.9.9'), isTrue);
    expect(Updater.isNewer('0.2.0', '0.2.0'), isFalse);
    expect(Updater.isNewer('0.1.9', '0.2.0'), isFalse);
  });
}
