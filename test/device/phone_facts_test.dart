import 'package:bilifast/app/form_factor.dart';
import 'package:bilifast/device/ios/device_api.g.dart';
import 'package:bilifast/device/phone_facts.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

/// DeviceChannel.swift's answer. Every value is made up.
final class _Host extends DeviceHostApi {
  @override
  Future<NativePhone> phone() async => NativePhone(
    identifier: 'iPhone99,9',
    systemVersion: '31.4.1',
    darwin: '30.2.5',
    shortEdge: 1111,
    longEdge: 2222,
    language: 'zh-Hans',
    region: 'GB',
    timeZone: 'Europe/London',
    memory: 3333,
  );
}

void main() {
  test("each of the phone's facts lands in its own field", () async {
    final facts = await hostPhoneFacts(host: _Host());
    expect(facts.model, 'iPhone99,9');
    expect(facts.osVersion, '31.4.1');
    expect(facts.darwin, '30.2.5');
    expect(facts.shortEdge, 1111);
    expect(facts.longEdge, 2222);
    expect('${facts.locale}', 'zh-Hans_GB');
    expect(facts.region, 'GB');
    expect(facts.timeZone, 'Europe/London');
    expect(facts.memory, 3333);
  });

  testWidgets("the screen's points are the view's, then the display's, then the pixels at 3x", (tester) async {
    final (view, display) = (tester.view, tester.view.display);
    addTearDown(view.reset);
    addTearDown(display.reset);
    Future<(int, int)> points(Size drawn, Size panel, double ratio) async {
      view
        ..physicalSize = drawn
        ..devicePixelRatio = ratio;
      display
        ..size = panel
        ..devicePixelRatio = ratio;
      final facts = await hostPhoneFacts(host: _Host(), screen: tester.platformDispatcher);
      expect((facts.shortEdge, facts.longEdge), (1111, 2222), reason: 'the pixels stay the phone\'s own');
      return (facts.shortPoints, facts.longPoints);
    }

    const iphone11 = Size(828, 1792);
    expect(await points(iphone11, iphone11, 2), (414, 896));
    expect(await points(iphone11.flipped, iphone11, 2), (414, 896), reason: 'turned on its side');
    expect(await points(const Size(1125, 2436), const Size(1080, 2340), 3), (
      375,
      812,
    ), reason: 'a mini draws more than its panel has');
    expect(await points(Size.zero, iphone11, 2), (414, 896), reason: 'no view laid out yet');
    expect(await points(Size.zero, Size.zero, 2), (370, 741), reason: 'nothing known yet');
  });

  test('the phone is asked for its facts, the iPad is not', () {
    for (final device in FormFactor.values) {
      expect(phoneFactsFor(device), switch (device) {
        FormFactor.phone => hostPhoneFacts,
        FormFactor.pad => isNull,
      });
    }
  });
}
