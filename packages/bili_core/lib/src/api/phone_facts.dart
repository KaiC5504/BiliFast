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

/// The phone the iPhone identity's calls are made from, as the official app names it.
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
  /// as a true 3x, as most are.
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
  }) => PhoneFacts(
    model: _names[identifier] ?? identifier,
    osVersion: osVersion,
    darwin: darwin,
    shortEdge: shortEdge,
    longEdge: longEdge,
    shortPoints: shortPoints ?? (shortEdge / 3).round(),
    longPoints: longPoints ?? (longEdge / 3).round(),
    locale: PhoneLocale.parse(language, region: region),
    region: region,
    timeZone: timeZone,
    memory: memory,
  );

  /// The phone whose calls were read, for a device that doesn't name its own (the iPad, the PC).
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
  };
}
