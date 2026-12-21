import 'package:bili_core/devlog.dart';
import 'package:bilifast/offline/auto/fav_auto_cache.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const first = OfflineFavFolder(id: 31, title: '默认收藏夹');
  const second = OfflineFavFolder(id: 32, title: '二乃');
  const third = OfflineFavFolder(id: 33, title: '三玖');

  late DateTime clock;
  late OfflinePrefs prefs;

  setUp(() {
    clock = DateTime(2026, 11, 30, 12);
    prefs = OfflinePrefs.memory(
      autoCacheFavourites: true,
      now: () => clock,
      logger: Logger(session: 'test'),
    );
  });

  int seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

  OfflineFavFolder? pick(List<OfflineFavFolder> folders, {int? at}) =>
      folderFor(folders, favouritedAt: at ?? seconds(clock), prefs: prefs);

  test('the first folder in the sheet\'s order whose 自动缓存 is on', () async {
    expect(pick(const [first, second, third]), first);
    expect(pick(const [third, second, first]), third);

    await prefs.setAutoCacheFolder(31, false);
    expect(pick(const [first, second, third]), second);
    expect(pick(const [first, third, second]), third);
  });

  test('none, when every folder is off or there are none', () async {
    await prefs.setAutoCacheFolder(31, false);
    await prefs.setAutoCacheFolder(32, false);
    expect(pick(const [first, second]), isNull);
    expect(pick(const []), isNull);
  });

  test('a folder turned back on takes only favourites made since, to the second', () async {
    await prefs.setAutoCacheFolder(32, false);
    clock = clock.add(const Duration(minutes: 1, milliseconds: 600));
    await prefs.setAutoCacheFolder(32, true);
    final on = seconds(clock);

    expect(pick(const [second], at: on - 1), isNull, reason: 'favourited while 二乃 was off');
    expect(pick(const [second, first], at: on - 1), first);
    expect(pick(const [second, first], at: on), second, reason: 'in the second it was turned on');
    expect(pick(const [second, first], at: on + 60), second);
  });

  test('a favourite of unknown time counts only in a folder never turned back on', () async {
    await prefs.setAutoCacheFolder(32, false);
    await prefs.setAutoCacheFolder(32, true);
    expect(folderFor(const [second], favouritedAt: null, prefs: prefs), isNull);
    expect(folderFor(const [second, first], favouritedAt: null, prefs: prefs), first);
  });

  test('the folder it picks carries no time until a request takes it', () {
    final picked = pick(const [second])!;
    expect(picked.favouritedAt, isNull);
    expect(picked.withTime(1764475200), const OfflineFavFolder(id: 32, title: '二乃', favouritedAt: 1764475200));
    expect(picked.withTime(null), second);
  });
}
