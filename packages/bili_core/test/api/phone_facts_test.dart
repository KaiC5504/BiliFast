import 'package:bili_core/api.dart';
import 'package:test/test.dart';

void main() {
  PhoneFacts phone(String identifier) => PhoneFacts.of(
    identifier: identifier,
    osVersion: '27.2.1',
    darwin: '27.2.0',
    shortEdge: 1206,
    longEdge: 2622,
    language: 'zh-Hans-CN',
  );

  test('a known model goes by its marketing name, another by its identifier', () {
    const names = {
      'iPhone12,1': 'iPhone 11',
      'iPhone12,3': 'iPhone 11 Pro',
      'iPhone12,5': 'iPhone 11 Pro Max',
      'iPhone12,8': 'iPhone SE (2nd generation)',
      'iPhone13,1': 'iPhone 12 mini',
      'iPhone13,2': 'iPhone 12',
      'iPhone13,3': 'iPhone 12 Pro',
      'iPhone13,4': 'iPhone 12 Pro Max',
      'iPhone14,2': 'iPhone 13 Pro',
      'iPhone14,3': 'iPhone 13 Pro Max',
      'iPhone14,4': 'iPhone 13 mini',
      'iPhone14,5': 'iPhone 13',
      'iPhone14,6': 'iPhone SE (3rd generation)',
      'iPhone14,7': 'iPhone 14',
      'iPhone14,8': 'iPhone 14 Plus',
      'iPhone15,2': 'iPhone 14 Pro',
      'iPhone15,3': 'iPhone 14 Pro Max',
      'iPhone15,4': 'iPhone 15',
      'iPhone15,5': 'iPhone 15 Plus',
      'iPhone16,1': 'iPhone 15 Pro',
      'iPhone16,2': 'iPhone 15 Pro Max',
      'iPhone17,1': 'iPhone 16 Pro',
      'iPhone17,2': 'iPhone 16 Pro Max',
      'iPhone17,3': 'iPhone 16',
      'iPhone17,4': 'iPhone 16 Plus',
      'iPhone17,5': 'iPhone 16e',
      'iPhone18,1': 'iPhone 17 Pro',
      'iPhone18,2': 'iPhone 17 Pro Max',
      'iPhone18,3': 'iPhone 17',
      'iPhone18,4': 'iPhone Air',
      'iPhone18,5': 'iPhone 17e',
      'iPhone19,2': 'iPhone 18 Pro',
      'iPhone19,3': 'iPhone 18 Pro Max',
      'iPhone19,4': 'iPhone Duo',
      'iPhone19,7': 'iPhone 18 Pro Max',
      'iPad7,12': 'iPad (7th generation)',
      'iPad8,1': 'iPad Pro 11-inch',
      'iPad11,3': 'iPad Air (3rd generation)',
      'iPad13,7': 'iPad Pro 11-inch (3rd generation)',
      'iPad14,1': 'iPad mini (6th generation)',
      'iPad15,8': 'iPad (A16)',
      'iPad16,5': 'iPad Pro 13-inch (M4)',
      'iPad16,9': 'iPad Air 11-inch (M4)',
      'iPad16,10': 'iPad Air 13-inch (M4)',
      'iPad17,2': 'iPad Pro 11-inch (M5)',
      'iPad19,1': 'iPad mini (A20 Pro)',
    };
    for (final MapEntry(key: identifier, value: name) in names.entries) {
      expect(phone(identifier).model, name, reason: identifier);
    }
    expect(phone('iPhone99,1').model, 'iPhone99,1');
  });

  test('without its points a phone counts as a true 3x, an iPad as a 2x', () {
    final facts = phone('iPhone18,1');
    expect((facts.shortPoints, facts.longPoints), (402, 874));
    final pad = phone('iPad13,4');
    expect((pad.shortPoints, pad.longPoints), (603, 1311));
    expect((PhoneFacts.recorded.shortPoints, PhoneFacts.recorded.longPoints), (440, 956));
  });

  test('the screen is the feed field, in pixels', () {
    expect(phone('iPhone18,1').screen, '{"short_edge":"1206","long_edge":"2622"}');
  });

  test("a locale keeps the language's own parts, and takes the phone's region where it names none", () {
    String locale(String tag, [String? region]) => '${PhoneLocale.parse(tag, region: region)}';
    expect(locale('zh-Hans-CN', 'GB'), 'zh-Hans_CN');
    expect(locale('zh_Hans_CN', 'GB'), 'zh-Hans_CN');
    expect(locale('en-GB'), 'en_GB');
    expect(locale('zh-Hans', 'GB'), 'zh-Hans_GB');
    expect(locale('zh-yue-Hant', 'GB'), 'zh-Hant_GB', reason: 'a three-letter part is no region');
    expect(locale('ja', 'JP'), 'ja_JP');
    expect(locale('es-419', 'MX'), 'es_419');
    expect(locale('en'), 'en');
  });
}
