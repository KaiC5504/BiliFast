import 'package:bilifast/app/form_factor.dart';
import 'package:bilifast/device/ios/device_api.g.dart';
import 'package:bilifast/device/phone_facts.dart';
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

  test('the phone is asked for its facts, the iPad is not', () {
    for (final device in FormFactor.values) {
      expect(phoneFactsFor(device), switch (device) {
        FormFactor.phone => hostPhoneFacts,
        FormFactor.pad => isNull,
      });
    }
  });
}
