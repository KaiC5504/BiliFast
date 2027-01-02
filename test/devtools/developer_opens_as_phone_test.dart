import 'package:bili_core/devlog.dart';
import 'package:bilifast/app/form_factor.dart';
import 'package:bilifast/settings/settings_page.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'developer_world.dart';

/// 开发者's 使用官方接口: the iPhone app's own calls are made or the website's alone, kept in
/// player_prefs.json and applied at launch.
void main() {
  late PlayerPrefs prefs;
  late MemorySink sink;

  setUp(() {
    prefs = PlayerPrefs.memory();
    sink = MemorySink();
    Logger.shared.add(sink);
    addTearDown(() => Logger.shared.remove(sink));
  });

  final row = find.byKey(const ValueKey('dev-opens-as-phone'));
  final onIphone = TargetPlatformVariant.only(TargetPlatform.iOS);

  bool on(WidgetTester tester) =>
      tester.widget<SettingsSwitch>(find.descendant(of: row, matching: find.byType(SettingsSwitch))).on;

  List<LogValue?> changes() => [
    for (final event in sink.events)
      if (event.msg == 'settings developer' && event.f['key'] == const LogString('opensAsPhone')) event.f['value'],
  ];

  testWidgets('on by default; pressed, and through VoiceOver, it is kept and reaches the client at once', (
    tester,
  ) async {
    final world = DeveloperWorld();
    await world.show(tester, prefs: prefs, appAuth: StubAppAuth());
    final client = world.environment.client;
    expect(find.descendant(of: row, matching: find.text('使用官方接口')), findsOneWidget);
    expect(on(tester), isTrue);
    expect(client.opensAsPhone, isTrue);
    double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
    expect(top('dev-opens-as-phone'), allOf(greaterThan(top('dev-codec-memory')), lessThan(top('app-auth-state'))));

    await press(tester, row);
    expect(on(tester), isFalse);
    expect(prefs.opensAsPhone, isFalse);
    expect(client.opensAsPhone, isFalse);

    final semantics = tester.ensureSemantics();
    tester.semantics.tap(find.semantics.byLabel('使用官方接口'));
    await tester.pumpAndSettle();
    expect(on(tester), isTrue);
    expect(prefs.opensAsPhone, isTrue);
    expect(client.opensAsPhone, isTrue);
    semantics.dispose();

    expect(changes(), const [LogString('false'), LogString('true')]);
  }, variant: onIphone);

  testWidgets('the kept choice is the client\'s from launch, and what the row shows', (tester) async {
    final saved = PlayerPrefs.shared;
    addTearDown(() => PlayerPrefs.shared = saved);
    PlayerPrefs.shared = prefs..opensAsPhone = false;
    final world = DeveloperWorld();
    await world.prepare();
    expect(world.environment.client.opensAsPhone, isFalse);

    await DeveloperWorld().show(tester, prefs: prefs);
    expect(on(tester), isFalse);
    expect(changes(), isEmpty);
  }, variant: onIphone);

  testWidgets('the iPad has it too', (tester) async {
    FormFactor.device = FormFactor.pad;
    addTearDown(() => FormFactor.device = FormFactor.phone);
    final world = DeveloperWorld();
    await world.show(tester, prefs: prefs, appAuth: StubAppAuth());
    await press(tester, row);
    expect(on(tester), isFalse);
    expect(world.environment.client.opensAsPhone, isFalse);
  }, variant: onIphone);

  testWidgets('the PC, which can\'t make the calls, has no such row', (tester) async {
    await DeveloperWorld().show(tester, prefs: prefs, appAuth: StubAppAuth());
    expect(find.byKey(const ValueKey('dev-codec-memory')), findsOneWidget);
    expect(row, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
