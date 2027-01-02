import 'dart:convert';

/// A language as iOS names it, in the parts Bilibili's calls carry apart.
final class PhoneLocale {
  const PhoneLocale({required this.language, this.script, this.region});

  /// From iOS's preferred language ([tag], `zh-Hans-CN`, `en-GB`), with [region], the phone's own, where the tag names
  /// none.
  factory PhoneLocale.parse(String tag, {String? region}) {
    final parts = tag.split(RegExp('[-_]'));
    final script = parts.skip(1).where((part) => part.length == 4).firstOrNull;
    final named = parts.skip(1).where((part) => part.length == 2 || int.tryParse(part) != null).firstOrNull;
    return PhoneLocale(language: parts.first, script: script, region: named ?? region);
  }

  final String language;
  final String? script;
  final String? region;

  /// `zh-Hans_CN`, `en_GB`: a call's `s_locale`.
  @override
  String toString() => [
    [language, ?script].join('-'),
    ?region,
  ].join('_');
}

/// The iPhone or iPad the iPhone identity's calls are made from, as the official app names it.
final class PhoneFacts {
  const PhoneFacts({
    required this.model,
    required this.osVersion,
    required this.darwin,
    required this.shortEdge,
    required this.longEdge,
    required this.shortPoints,
    required this.longPoints,
    required this.locale,
    this.region,
    this.timeZone,
    this.memory,
  });

  /// [identifier] is iOS's (`iPhone18,2`); a model [_names] doesn't know goes by it. Without its points a phone counts
  /// as a true 3x, as most are, and an iPad as a 2x, as all are.
  factory PhoneFacts.of({
    required String identifier,
    required String osVersion,
    required String darwin,
    required int shortEdge,
    required int longEdge,
    int? shortPoints,
    int? longPoints,
    required String language,
    String? region,
    String? timeZone,
    int? memory,
  }) {
    final scale = identifier.startsWith('iPad') ? 2 : 3;
    return PhoneFacts(
      model: _names[identifier] ?? identifier,
      osVersion: osVersion,
      darwin: darwin,
      shortEdge: shortEdge,
      longEdge: longEdge,
      shortPoints: shortPoints ?? (shortEdge / scale).round(),
      longPoints: longPoints ?? (longEdge / scale).round(),
      locale: PhoneLocale.parse(language, region: region),
      region: region,
      timeZone: timeZone,
      memory: memory,
    );
  }

  /// The phone whose calls were read, for a device that doesn't name its own (the PC).
  static const recorded = PhoneFacts(
    model: 'iPhone 17 Pro Max',
    osVersion: '27.2',
    darwin: '27.2.0',
    shortEdge: 1320,
    longEdge: 2868,
    shortPoints: 440,
    longPoints: 956,
    locale: PhoneLocale(language: 'zh', script: 'Hans', region: 'CN'),
  );

  /// The marketing name.
  final String model;
  final String osVersion;

  /// The kernel's release, which doesn't follow [osVersion]'s last part.
  final String darwin;

  /// The screen in pixels.
  final int shortEdge;
  final int longEdge;

  /// The screen in points, which not every phone draws at 3 pixels each: an iPhone 11 has 2, and a mini draws at 3 and
  /// scales the picture down.
  final int shortPoints;
  final int longPoints;
  final PhoneLocale locale;

  /// The phone's region setting, `GB`.
  final String? region;

  /// `Asia/Shanghai`.
  final String? timeZone;

  /// Bytes.
  final int? memory;

  /// The screen as the player's calls name it.
  Map<String, String> get edges => {'short_edge': '$shortEdge', 'long_edge': '$longEdge'};

  /// [edges] as the feeds' `player_extra_content`.
  String get screen => jsonEncode(edges);

  static const _names = {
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
    'iPad7,5': 'iPad (6th generation)',
    'iPad7,6': 'iPad (6th generation)',
    'iPad7,11': 'iPad (7th generation)',
    'iPad7,12': 'iPad (7th generation)',
    'iPad8,1': 'iPad Pro 11-inch',
    'iPad8,2': 'iPad Pro 11-inch',
    'iPad8,3': 'iPad Pro 11-inch',
    'iPad8,4': 'iPad Pro 11-inch',
    'iPad8,5': 'iPad Pro 12.9-inch (3rd generation)',
    'iPad8,6': 'iPad Pro 12.9-inch (3rd generation)',
    'iPad8,7': 'iPad Pro 12.9-inch (3rd generation)',
    'iPad8,8': 'iPad Pro 12.9-inch (3rd generation)',
    'iPad8,9': 'iPad Pro 11-inch (2nd generation)',
    'iPad8,10': 'iPad Pro 11-inch (2nd generation)',
    'iPad8,11': 'iPad Pro 12.9-inch (4th generation)',
    'iPad8,12': 'iPad Pro 12.9-inch (4th generation)',
    'iPad11,1': 'iPad mini (5th generation)',
    'iPad11,2': 'iPad mini (5th generation)',
    'iPad11,3': 'iPad Air (3rd generation)',
    'iPad11,4': 'iPad Air (3rd generation)',
    'iPad11,6': 'iPad (8th generation)',
    'iPad11,7': 'iPad (8th generation)',
    'iPad12,1': 'iPad (9th generation)',
    'iPad12,2': 'iPad (9th generation)',
    'iPad13,1': 'iPad Air (4th generation)',
    'iPad13,2': 'iPad Air (4th generation)',
    'iPad13,4': 'iPad Pro 11-inch (3rd generation)',
    'iPad13,5': 'iPad Pro 11-inch (3rd generation)',
    'iPad13,6': 'iPad Pro 11-inch (3rd generation)',
    'iPad13,7': 'iPad Pro 11-inch (3rd generation)',
    'iPad13,8': 'iPad Pro 12.9-inch (5th generation)',
    'iPad13,9': 'iPad Pro 12.9-inch (5th generation)',
    'iPad13,10': 'iPad Pro 12.9-inch (5th generation)',
    'iPad13,11': 'iPad Pro 12.9-inch (5th generation)',
    'iPad13,16': 'iPad Air (5th generation)',
    'iPad13,17': 'iPad Air (5th generation)',
    'iPad13,18': 'iPad (10th generation)',
    'iPad13,19': 'iPad (10th generation)',
    'iPad14,1': 'iPad mini (6th generation)',
    'iPad14,2': 'iPad mini (6th generation)',
    'iPad14,3': 'iPad Pro 11-inch (4th generation)',
    'iPad14,4': 'iPad Pro 11-inch (4th generation)',
    'iPad14,5': 'iPad Pro 12.9-inch (6th generation)',
    'iPad14,6': 'iPad Pro 12.9-inch (6th generation)',
    'iPad14,8': 'iPad Air 11-inch (M2)',
    'iPad14,9': 'iPad Air 11-inch (M2)',
    'iPad14,10': 'iPad Air 13-inch (M2)',
    'iPad14,11': 'iPad Air 13-inch (M2)',
    'iPad15,3': 'iPad Air 11-inch (M3)',
    'iPad15,4': 'iPad Air 11-inch (M3)',
    'iPad15,5': 'iPad Air 13-inch (M3)',
    'iPad15,6': 'iPad Air 13-inch (M3)',
    'iPad15,7': 'iPad (A16)',
    'iPad15,8': 'iPad (A16)',
    'iPad16,1': 'iPad mini (A17 Pro)',
    'iPad16,2': 'iPad mini (A17 Pro)',
    'iPad16,3': 'iPad Pro 11-inch (M4)',
    'iPad16,4': 'iPad Pro 11-inch (M4)',
    'iPad16,5': 'iPad Pro 13-inch (M4)',
    'iPad16,6': 'iPad Pro 13-inch (M4)',
    'iPad16,8': 'iPad Air 11-inch (M4)',
    'iPad16,9': 'iPad Air 11-inch (M4)',
    'iPad16,10': 'iPad Air 13-inch (M4)',
    'iPad16,11': 'iPad Air 13-inch (M4)',
    'iPad17,1': 'iPad Pro 11-inch (M5)',
    'iPad17,2': 'iPad Pro 11-inch (M5)',
    'iPad17,3': 'iPad Pro 13-inch (M5)',
    'iPad17,4': 'iPad Pro 13-inch (M5)',
    'iPad19,1': 'iPad mini (A20 Pro)',
    'iPad19,2': 'iPad mini (A20 Pro)',
  };
}
