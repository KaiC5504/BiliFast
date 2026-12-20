import 'package:bilifast/player/keep_awake.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sends only when the first hold starts and the last one ends', () async {
    final sent = <bool>[];
    final awake = KeepAwake((on) async => sent.add(on));
    final page = Object(), test = Object();
    awake.hold(page, true);
    awake.hold(page, true);
    awake.hold(test, true);
    awake.hold(page, false);
    expect(awake.on, isTrue);
    awake.hold(test, false);
    awake.hold(test, false);
    await Future<void>.delayed(Duration.zero);
    expect(sent, [true, false]);
    expect(awake.on, isFalse);
  });
}
