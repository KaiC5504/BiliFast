import 'dart:convert';
import 'dart:io';

import 'package:bili_core/devlog.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _ignored(MemorySink sink) => [
  for (final event in sink.events)
    if (event.msg == 'offline prefs value ignored') (event.f['key']! as LogString).value,
];

void main() {
  late Directory folder;
  late String path;
  late MemorySink sink;
  late Logger logger;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('offline_prefs');
    path = '${folder.path}${Platform.pathSeparator}offline_prefs.json';
    sink = MemorySink();
    logger = Logger(session: 'test')..add(sink);
  });

  tearDown(() => folder.deleteSync(recursive: true));

  test('收藏后自动缓存 starts off and Wi-Fi only on, with no file and in memory', () async {
    for (final prefs in [OfflinePrefs.memory(), await OfflinePrefs.load(path, logger: logger)]) {
      expect(prefs.autoCacheFavourites, isFalse);
      expect(prefs.autoCacheWifiOnly, isTrue);
    }
    expect(File(path).existsSync(), isFalse, reason: 'nothing is written until it changes');
  });

  test('a change is kept for the next launch and notifies', () async {
    final prefs = await OfflinePrefs.load(path, logger: logger);
    var notified = 0;
    prefs.addListener(() => notified++);
    await prefs.setAutoCacheFavourites(true);
    await prefs.setAutoCacheWifiOnly(false);
    await prefs.setAutoCacheWifiOnly(false);
    expect(notified, 2, reason: 'the same value again changes nothing');
    expect(jsonDecode(File(path).readAsStringSync()), {
      'autoCacheFavourites': true,
      'autoCacheWifiOnly': false,
      'folderOrder': 'forward',
    });

    final again = await OfflinePrefs.load(path, logger: logger);
    expect(again.autoCacheFavourites, isTrue);
    expect(again.autoCacheWifiOnly, isFalse);
  });

  test('a refused save puts the old value back, heard, and throws; the log names no path', () async {
    File('${folder.path}${Platform.pathSeparator}blocked').writeAsStringSync('a file where the folder should be');
    final blocked = [folder.path, 'blocked', 'offline_prefs.json'].join(Platform.pathSeparator);
    final prefs = await OfflinePrefs.load(blocked, logger: logger);
    final heard = <(bool, bool)>[];
    prefs.addListener(() => heard.add((prefs.autoCacheFavourites, prefs.autoCacheWifiOnly)));

    await expectLater(prefs.setAutoCacheFavourites(true), throwsA(isA<FileSystemException>()));
    expect(prefs.autoCacheFavourites, isFalse);
    await expectLater(prefs.setAutoCacheWifiOnly(false), throwsA(isA<FileSystemException>()));
    expect(prefs.autoCacheWifiOnly, isTrue);
    expect(heard, [(true, true), (false, true), (false, false), (false, true)]);

    final lines = [
      for (final event in sink.events)
        if (event.msg == 'offline prefs not saved') event,
    ];
    expect(lines, hasLength(2));
    for (final event in lines) {
      expect(event.f['error'], isA<LogString>().having((error) => error.value, 'value', matches(r'^os error \d+$')));
    }
    expect([for (final event in sink.events) '${event.toJson()}'].join(), isNot(contains('blocked')));
  });

  test('two changes made at once both land', () async {
    final prefs = await OfflinePrefs.load(path, logger: logger);
    final first = prefs.setAutoCacheFavourites(true);
    final second = prefs.setAutoCacheWifiOnly(false);
    await Future.wait([first, second]);
    expect(jsonDecode(File(path).readAsStringSync()), {
      'autoCacheFavourites': true,
      'autoCacheWifiOnly': false,
      'folderOrder': 'forward',
    });
  });

  test('a value of the wrong type falls back alone; an unreadable file is set aside', () async {
    File(path).writeAsStringSync(jsonEncode({'autoCacheFavourites': true, 'autoCacheWifiOnly': 'yes'}));
    final prefs = await OfflinePrefs.load(path, logger: logger);
    expect(prefs.autoCacheFavourites, isTrue);
    expect(prefs.autoCacheWifiOnly, isTrue);

    File(path).writeAsStringSync('{');
    expect((await OfflinePrefs.load(path, logger: logger)).autoCacheFavourites, isFalse);
    expect(File('$path.bad').existsSync(), isTrue);
  });

  test('收藏夹默认排序, each line\'s order and each folder\'s 自动缓存 are kept for the next launch', () async {
    var now = DateTime(2026, 12, 21, 9);
    final prefs = await OfflinePrefs.load(path, logger: logger, now: () => now);
    expect(prefs.folderOrder, LineOrder.forward);
    expect(prefs.lineOrder('f7'), isNull);
    expect(prefs.autoCachesFolder(7), isTrue);
    expect(prefs.autoCacheOnSince(7), isNull);
    var notified = 0;
    prefs.addListener(() => notified++);

    await prefs.setFolderOrder(LineOrder.reverse);
    await prefs.setLineOrder('c3', LineOrder.reverse);
    await prefs.setAutoCacheFolder(7, false);
    await prefs.setAutoCacheFolder(8, false);
    now = DateTime(2026, 12, 21, 10);
    await prefs.setAutoCacheFolder(8, true);
    await prefs.setAutoCacheFolder(8, true);
    expect(notified, 5, reason: 'the same value again changes nothing');

    final again = await OfflinePrefs.load(path, logger: logger);
    expect(again.folderOrder, LineOrder.reverse);
    expect(again.lineOrder('c3'), LineOrder.reverse);
    expect(again.lineOrder('f7'), isNull);
    expect(again.autoCachesFolder(7), isFalse);
    expect(again.autoCacheOnSince(7), isNull);
    expect(again.autoCachesFolder(8), isTrue);
    expect(again.autoCacheOnSince(8), DateTime(2026, 12, 21, 10));
  });

  test('a refused save of a line\'s order or a folder\'s 自动缓存 puts the old one back', () async {
    File('${folder.path}${Platform.pathSeparator}blocked').writeAsStringSync('a file where the folder should be');
    final blocked = [folder.path, 'blocked', 'offline_prefs.json'].join(Platform.pathSeparator);
    final prefs = await OfflinePrefs.load(blocked, logger: logger);
    await expectLater(prefs.setLineOrder('f7', LineOrder.reverse), throwsA(isA<FileSystemException>()));
    expect(prefs.lineOrder('f7'), isNull);
    await expectLater(prefs.setAutoCacheFolder(7, false), throwsA(isA<FileSystemException>()));
    expect(prefs.autoCachesFolder(7), isTrue);
    await expectLater(prefs.setFolderOrder(LineOrder.reverse), throwsA(isA<FileSystemException>()));
    expect(prefs.folderOrder, LineOrder.forward);
  });

  test('a refused turn back on leaves the folder off, as the file holds it', () async {
    var now = DateTime(2026, 12, 21, 9);
    final prefs = await OfflinePrefs.load(path, logger: logger, now: () => now);
    await prefs.setAutoCacheFolder(7, false);
    await prefs.setAutoCacheFolder(7, true);
    await prefs.setAutoCacheFolder(7, false);
    Directory('$path.tmp').createSync();
    now = DateTime(2026, 12, 21, 11);
    await expectLater(prefs.setAutoCacheFolder(7, true), throwsA(isA<FileSystemException>()));
    expect(prefs.autoCachesFolder(7), isFalse);
    expect(prefs.autoCacheOnSince(7), isNull);
    expect((await OfflinePrefs.load(path, logger: logger)).autoCachesFolder(7), isFalse);
  });

  test('two refused saves of one value at once leave what the file holds, not the first change', () async {
    final prefs = await OfflinePrefs.load(path, logger: logger, now: () => DateTime(2026, 12, 21, 9));
    await prefs.setLineOrder('c3', LineOrder.reverse);
    Directory('$path.tmp').createSync();

    final saves = [
      prefs.setLineOrder('c8', LineOrder.reverse),
      prefs.setLineOrder('c8', LineOrder.forward),
      prefs.setLineOrder('c3', LineOrder.forward),
      prefs.setLineOrder('c3', LineOrder.reverse),
      prefs.setAutoCacheFolder(7, false),
      prefs.setAutoCacheFolder(7, true),
    ];
    for (final save in saves) {
      await expectLater(save, throwsA(isA<FileSystemException>()));
    }

    for (final shown in [prefs, await OfflinePrefs.load(path, logger: logger)]) {
      expect(shown.lineOrder('c8'), isNull);
      expect(shown.lineOrder('c3'), LineOrder.reverse);
      expect(shown.autoCachesFolder(7), isTrue);
      expect(shown.autoCacheOnSince(7), isNull, reason: 'never turned off, as far as the file knows');
    }
  });

  test('收藏夹默认排序, line orders and folders of the wrong type fall back alone, each logged by its key', () async {
    File(path).writeAsStringSync(
      jsonEncode({
        'autoCacheFavourites': true,
        'folderOrder': 3,
        'lineOrders': ['f7'],
        'autoCacheFolders': [7],
      }),
    );
    final prefs = await OfflinePrefs.load(path, logger: logger);
    expect(prefs.autoCacheFavourites, isTrue);
    expect(prefs.folderOrder, LineOrder.forward);
    expect(prefs.lineOrder('f7'), isNull);
    expect(prefs.autoCachesFolder(7), isTrue);
    expect(_ignored(sink), ['folderOrder', 'lineOrders', 'autoCacheFolders']);
    expect(File('$path.bad').existsSync(), isFalse);
  });

  test('a wrong entry in a map is left out, logged once by the map; a time past DateTime\'s range is one', () async {
    File(path).writeAsStringSync(
      jsonEncode({
        'autoCacheFavourites': true,
        'folderOrder': 'reverse',
        'lineOrders': {'f7': 'reverse', 'c3': 'sideways', 'v1': 2},
        'autoCacheFolders': {'7': null, '8': 1000, 'x': 5, '9': 'soon', '10': 9999999999999999},
      }),
    );
    final prefs = await OfflinePrefs.load(path, logger: logger);
    expect(prefs.autoCacheFavourites, isTrue);
    expect(prefs.folderOrder, LineOrder.reverse);
    expect(prefs.lineOrder('f7'), LineOrder.reverse);
    expect(prefs.lineOrder('c3'), isNull);
    expect(prefs.lineOrder('v1'), isNull);
    expect(prefs.autoCachesFolder(7), isFalse);
    expect(prefs.autoCacheOnSince(8), DateTime.fromMillisecondsSinceEpoch(1000));
    for (final folder in [9, 10]) {
      expect(prefs.autoCachesFolder(folder), isTrue);
      expect(prefs.autoCacheOnSince(folder), isNull);
    }
    expect(_ignored(sink), ['lineOrders', 'autoCacheFolders']);
    expect(sink.events.where((event) => event.msg == 'offline prefs unreadable, using defaults'), isEmpty);
    expect(File('$path.bad').existsSync(), isFalse);
  });

  test('a favourite time is kept with its 收藏夹 through JSON', () {
    const folder = OfflineFavFolder(id: 9, title: '默认收藏夹', favouritedAt: 1760000000);
    expect(OfflineFavFolder.fromJson(jsonDecode(jsonEncode(folder.toJson()))), folder);
    expect(OfflineFavFolder.fromJson({'id': 9, 'title': '默认收藏夹'})?.favouritedAt, isNull);
  });

  test('a request keeps its 合集 place and 收藏夹 through JSON; older entries read without them', () {
    const request = OfflineRequest(
      bvid: 'BV1',
      aid: 1,
      cid: 11,
      title: 't',
      duration: 60,
      cover: '',
      ownerMid: 2,
      ownerName: 'u',
      collection: OfflineCollection(id: 5, title: 'c', index: 3),
      favFolder: OfflineFavFolder(id: 9, title: '默认收藏夹'),
    );
    final back = OfflineRequest.fromJson(jsonDecode(jsonEncode(request.toJson())))!;
    expect(back.collection, const OfflineCollection(id: 5, title: 'c', index: 3));
    expect(back.favFolder, const OfflineFavFolder(id: 9, title: '默认收藏夹'));

    final old = OfflineRequest.fromJson({
      'bvid': 'BV1',
      'aid': 1,
      'cid': 11,
      'title': 't',
      'collection': {'id': 5, 'title': 'c'},
    })!;
    expect(old.collection?.index, isNull);
    expect(old.favFolder, isNull);
  });
}
