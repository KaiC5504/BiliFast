import 'dart:io';

import 'package:bilifast/offline/fake_offline_library.dart';
import 'package:bilifast/offline/offline_library.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:bilifast/offline/pages/offline_group_page.dart';
import 'package:bilifast/offline/pages/offline_shelf.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/skin/skin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _added = DateTime(2026, 10, 30, 17);
final _noSkin = ValueNotifier<Skin?>(null);

OfflineItem _part(
  int cid, {
  String? bvid,
  int page = 1,
  OfflineCollection? collection,
  OfflineFavFolder? favFolder,
  int minute = 0,
}) => OfflineItem(
  request: OfflineRequest(
    bvid: bvid ?? 'BV1part$cid',
    aid: cid,
    cid: cid,
    title: '视频$cid',
    duration: 120,
    cover: '',
    ownerMid: cid,
    ownerName: '测试UP',
    page: page,
    partTitle: bvid == null ? null : 'P$page',
    collection: collection,
    favFolder: favFolder,
  ),
  state: OfflineState.done,
  addedAt: _added.add(Duration(minutes: minute)),
  bytes: 1024,
  totalBytes: 1024,
);

OfflineCollection _episode(int index) => OfflineCollection(id: 7, title: '测试合集', index: index);
OfflineFavFolder _favourited(int at) => OfflineFavFolder(id: 5, title: '默认收藏夹', favouritedAt: at);

/// A 合集's three episodes, added out of their order.
List<OfflineItem> _season() => [
  _part(1, collection: _episode(0), minute: 3),
  _part(2, collection: _episode(1), minute: 1),
  _part(3, collection: _episode(2), minute: 2),
];

/// A 收藏夹's three videos: 12 favourited last, then 13, then 11.
List<OfflineItem> _folder() => [
  _part(11, favFolder: _favourited(100)),
  _part(12, favFolder: _favourited(300)),
  _part(13, favFolder: _favourited(200)),
];

/// A multi-part video's three parts.
List<OfflineItem> _video() => [
  _part(23, bvid: 'BV1multi', page: 3, minute: 1),
  _part(21, bvid: 'BV1multi', page: 1, minute: 2),
  _part(22, bvid: 'BV1multi', page: 2, minute: 3),
];

const _seasonLine = ShelfGroup.collection(7);
const _folderLine = ShelfGroup.favourite(5);
const _videoLine = ShelfGroup.video('BV1multi');

/// Prefs on a disk that refuses every write: a line's order shows, then the old one comes back as its save throws,
/// as [OfflinePrefs]'s.
class _RefusingPrefs extends ChangeNotifier implements OfflinePrefs {
  final _lines = <String, LineOrder>{};

  @override
  LineOrder get folderOrder => LineOrder.forward;

  @override
  LineOrder? lineOrder(String key) => _lines[key];

  @override
  Future<void> setLineOrder(String key, LineOrder value) async {
    final old = _lines[key];
    if (value == old) return;
    _lines[key] = value;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (old == null) {
      _lines.remove(key);
    } else {
      _lines[key] = old;
    }
    notifyListeners();
    throw const FileSystemException('No space left on device');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A line's page: its parts in the line's order (its own, else a 收藏夹's 收藏夹默认排序), and the sort row over them
/// that turns it.
void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  final toast = find.text('设置失败，请稍后重试');

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> show(WidgetTester tester, OfflineLibrary library, OfflinePrefs prefs, ShelfGroup group) async {
    tester.view
      ..physicalSize = const Size(440, 956)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 62, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OfflineGroupPage(
          key: ValueKey(group),
          group: group,
          title: '测试',
          library: library,
          prefs: prefs,
          skin: _noSkin,
          openItem: (_, _) {},
        ),
      ),
    );
    await settle(tester);
  }

  /// The parts listed, top to bottom.
  List<int> shown(WidgetTester tester) {
    final rows = find.byWidgetPredicate((widget) => widget.key is ValueKey<String> && _partKey(widget.key!) != null);
    final cids = [for (final element in rows.evaluate()) _partKey(element.widget.key!)!];
    final tops = {for (final cid in cids) cid: tester.getTopLeft(key('offline-part-$cid')).dy};
    return cids..sort((a, b) => tops[a]!.compareTo(tops[b]!));
  }

  String? label(WidgetTester tester) => tester.widget<Text>(key('offline-order-label')).data;

  Future<void> turn(WidgetTester tester) async {
    await tester.tap(key('offline-order'));
    await tester.pump();
  }

  group('the order', () {
    testWidgets('a 合集 lists its episodes in order, and the other way round once its order changes', (tester) async {
      final prefs = OfflinePrefs.memory();
      await show(tester, FakeOfflineLibrary(items: _season()), prefs, _seasonLine);
      expect(shown(tester), [1, 2, 3]);

      await prefs.setLineOrder('c7', LineOrder.reverse);
      await tester.pump();
      expect(shown(tester), [3, 2, 1], reason: 'rebuilt on the prefs, as when the offline page\'s 选集 turns it');
      expect(label(tester), '倒序');
    });

    testWidgets('a 收藏夹 follows 收藏夹默认排序 until it has its own; a 合集 and a video never do', (tester) async {
      final prefs = OfflinePrefs.memory(folderOrder: LineOrder.reverse);
      await show(tester, FakeOfflineLibrary(items: _folder()), prefs, _folderLine);
      expect(shown(tester), [11, 13, 12], reason: 'oldest favourite first');
      expect(label(tester), '最早在前');

      await prefs.setFolderOrder(LineOrder.forward);
      await tester.pump();
      expect(shown(tester), [12, 13, 11], reason: 'newest favourite first');
      expect(label(tester), '最新在前');

      await prefs.setLineOrder('f5', LineOrder.reverse);
      await tester.pump();
      expect(shown(tester), [11, 13, 12]);
      await prefs.setFolderOrder(LineOrder.reverse);
      await prefs.setFolderOrder(LineOrder.forward);
      await tester.pump();
      expect(shown(tester), [11, 13, 12], reason: 'its own order holds');

      await show(
        tester,
        FakeOfflineLibrary(items: _season()),
        OfflinePrefs.memory(folderOrder: LineOrder.reverse),
        _seasonLine,
      );
      expect(shown(tester), [1, 2, 3]);
      expect(label(tester), '正序');
      await show(
        tester,
        FakeOfflineLibrary(items: _video()),
        OfflinePrefs.memory(folderOrder: LineOrder.reverse),
        _videoLine,
      );
      expect(shown(tester), [21, 22, 23]);
      expect(label(tester), '正序');
    });
  });

  group('the sort row', () {
    testWidgets('the list\'s first item: N个视频 at the left, the order at the right', (tester) async {
      final library = FakeOfflineLibrary(items: _season());
      await show(tester, library, OfflinePrefs.memory(), _seasonLine);
      final row = tester.getRect(key('offline-sort'));
      expect(find.descendant(of: key('offline-group'), matching: key('offline-sort')), findsOneWidget);
      expect(row.width, 440);
      expect(row.bottom, tester.getTopLeft(key('offline-part-1')).dy);
      expect(tester.widget<Text>(key('offline-count')).data, '3个视频');
      expect(tester.getRect(key('offline-count')).left, 12);
      expect(tester.getRect(key('offline-order-label')).right, 428);
      expect(key('offline-order-down'), findsOneWidget);

      await library.delete([2]);
      await tester.pump();
      expect(tester.widget<Text>(key('offline-count')).data, '2个视频');
    });

    for (final (line, items, labels) in [
      (_folderLine, _folder, ('最新在前', '最早在前')),
      (_seasonLine, _season, ('正序', '倒序')),
      (_videoLine, _video, ('正序', '倒序')),
    ]) {
      testWidgets('${line.key} reads ${labels.$1}, then ${labels.$2} with the glyph\'s arrow up', (tester) async {
        final prefs = OfflinePrefs.memory();
        await show(tester, FakeOfflineLibrary(items: items()), prefs, line);
        expect(label(tester), labels.$1);
        expect(key('offline-order-down'), findsOneWidget);
        final glyph = tester.getRect(key('offline-order-down'));
        await prefs.setLineOrder(line.key, LineOrder.reverse);
        await tester.pump();
        expect(label(tester), labels.$2);
        expect(key('offline-order-up'), findsOneWidget);
        expect(key('offline-order-down'), findsNothing);
        expect(tester.getRect(key('offline-order-up')), glyph, reason: 'the arrow turns where it is');
      });
    }

    testWidgets('a tap saves the line\'s own order and turns the list; another turns it back', (tester) async {
      final prefs = OfflinePrefs.memory();
      await show(tester, FakeOfflineLibrary(items: _folder()), prefs, _folderLine);
      await turn(tester);
      expect(prefs.lineOrder('f5'), LineOrder.reverse);
      expect(prefs.folderOrder, LineOrder.forward, reason: '收藏夹默认排序 stays as it was');
      expect(shown(tester), [11, 13, 12]);
      expect(label(tester), '最早在前');

      await turn(tester);
      expect(prefs.lineOrder('f5'), LineOrder.forward);
      expect(shown(tester), [12, 13, 11]);
      expect(label(tester), '最新在前');
      expect(toast, findsNothing);
    });

    testWidgets('a refused save turns the list back and says so', (tester) async {
      final prefs = _RefusingPrefs();
      await show(tester, FakeOfflineLibrary(items: _season()), prefs, _seasonLine);
      await turn(tester);
      expect(shown(tester), [3, 2, 1], reason: 'shown at once, before the save answers');
      expect(label(tester), '倒序');
      expect(toast, findsNothing);

      await tester.pump(const Duration(milliseconds: 400));
      expect(prefs.lineOrder('c7'), isNull);
      expect(shown(tester), [1, 2, 3]);
      expect(label(tester), '正序');
      expect(toast, findsOneWidget);
      for (var second = 0; second < 4; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(toast, findsNothing);
    });

    testWidgets('in edit mode the row stays where it is and a tap doesn\'t turn it', (tester) async {
      final prefs = OfflinePrefs.memory();
      await show(tester, FakeOfflineLibrary(items: _season()), prefs, _seasonLine);
      final row = tester.getRect(key('offline-sort'));
      await tester.tap(key('offline-edit'));
      await settle(tester);
      expect(key('offline-edit-bar'), findsOneWidget);
      expect(tester.getRect(key('offline-sort')), row);

      await turn(tester);
      expect(prefs.lineOrder('c7'), isNull);
      expect(shown(tester), [1, 2, 3]);
      expect(label(tester), '正序');

      await tester.tap(key('offline-done'));
      await settle(tester);
      await turn(tester);
      expect(prefs.lineOrder('c7'), LineOrder.reverse);
    });

    testWidgets('in edit mode the order is greyed as 稍后再看\'s strip is, and the count is not', (tester) async {
      await show(tester, FakeOfflineLibrary(items: _season()), OfflinePrefs.memory(), _seasonLine);
      List<Color?> inks() => [
        tester.widget<Text>(key('offline-order-label')).style?.color,
        for (final glyph in tester.widgetList<Image>(
          find.descendant(of: key('offline-order-down'), matching: find.byType(Image)),
        ))
          glyph.color,
      ];
      Color? count() => tester.widget<Text>(key('offline-count')).style?.color;
      expect(inks(), [CountSortRowTheme.sortInk, CountSortRowTheme.sortInk, CountSortRowTheme.sortInk]);

      await tester.tap(key('offline-edit'));
      await settle(tester);
      expect(inks(), [WatchLaterTheme.greyOff, WatchLaterTheme.greyOff, WatchLaterTheme.greyOff]);
      expect(count(), CountSortRowTheme.countInk);

      await tester.tap(key('offline-done'));
      await settle(tester);
      expect(inks(), [CountSortRowTheme.sortInk, CountSortRowTheme.sortInk, CountSortRowTheme.sortInk]);
    });

    testWidgets('the order is a button VoiceOver can press, but not in edit mode', (tester) async {
      final semantics = tester.ensureSemantics();
      final prefs = OfflinePrefs.memory();
      await show(tester, FakeOfflineLibrary(items: _season()), prefs, _seasonLine);
      expect(find.semantics.byLabel('3个视频'), findsOne);
      expect(
        tester.getSemantics(key('offline-order')),
        isSemantics(label: '排序方式，正序', isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true),
      );
      tester.semantics.tap(find.semantics.byLabel('排序方式，正序'));
      await tester.pump();
      expect(prefs.lineOrder('c7'), LineOrder.reverse);
      expect(tester.getSemantics(key('offline-order')), isSemantics(label: '排序方式，倒序'));

      await tester.tap(key('offline-edit'));
      await settle(tester);
      expect(
        tester.getSemantics(key('offline-order')),
        isSemantics(label: '排序方式，倒序', isButton: true, hasEnabledState: true, isEnabled: false, hasTapAction: false),
      );

      await tester.tap(key('offline-done'));
      await settle(tester);
      expect(
        tester.getSemantics(key('offline-order')),
        isSemantics(label: '排序方式，倒序', isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true),
      );
      semantics.dispose();
    });
  });
}

int? _partKey(Key key) {
  if (key case ValueKey<String>(:final value) when value.startsWith('offline-part-')) {
    return int.tryParse(value.substring('offline-part-'.length));
  }
  return null;
}
