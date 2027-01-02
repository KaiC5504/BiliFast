import 'dart:async';
import 'dart:io';

import 'package:bili_core/api.dart' show CommentPicture;
import 'package:bili_core/devlog.dart';
import 'package:bilifast/comments/picture_actions.dart';
import 'package:bilifast/shared/ios/picture_api.g.dart' show PictureSaved;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

const _picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/secret-name.gif', width: 400, height: 300);
const _other = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/other.gif', width: 400, height: 300);
const _tapped = Rect.fromLTWH(155, 400, 66, 67);
const _tappedAgain = Rect.fromLTWH(23, 400, 66, 67);

PictureSaved _saved({bool saved = true, bool converted = false, List<String> errors = const []}) =>
    PictureSaved(saved: saved, converted: converted, errors: errors);

/// Actions over made-up files: each picture's answer waits for [files] to have one.
final class _Rig {
  final fetched = <String>[];
  final files = <String, Completer<File>>{};
  final shared = <(String, String?, Rect)>[];
  final saved = <String>[];
  Object? shareError;
  int accessAsks = 0;
  Future<bool> Function() access = () async => true;
  Future<PictureSaved> Function() saveAnswer = () async => _saved();

  late final actions = PictureActions(
    original: (picture) {
      fetched.add(picture.url);
      return (files[picture.url] = Completer<File>()).future;
    },
    share: (file, {mimeType, required origin}) async {
      if (shareError case final error?) throw error;
      shared.add((file.path, mimeType, origin));
    },
    mayAdd: () {
      accessAsks++;
      return access();
    },
    save: (path) {
      saved.add(path);
      return saveAnswer();
    },
  );

  late BuildContext viewer;

  /// What the viewer opens over.
  late BuildContext page;
  final _shown = ValueNotifier(true);

  Future<void> mount(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: ValueListenableBuilder(
        valueListenable: _shown,
        builder: (context, shown, _) {
          page = context;
          if (!shown) return const SizedBox.shrink();
          return Builder(
            builder: (context) {
              viewer = context;
              return const SizedBox.expand();
            },
          );
        },
      ),
    ),
  );

  Future<void> closeViewer(WidgetTester tester) async {
    _shown.value = false;
    await tester.pump();
    expect(viewer.mounted, isFalse);
  }

  Future<void> openViewer(WidgetTester tester) async {
    _shown.value = true;
    await tester.pump();
    expect(viewer.mounted, isTrue);
  }

  void arrive([CommentPicture picture = _picture, String path = '/pictures/a.gif']) =>
      files[picture.url]!.complete(File(path));
}

Future<void> _toastGone(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late _Rig rig;
  late MemorySink sink;
  setUp(() {
    rig = _Rig();
    sink = MemorySink();
    Logger.shared.add(sink);
  });
  tearDown(() => Logger.shared.remove(sink));

  LogEvent logged() => sink.events.singleWhere((event) => event.msg.startsWith('picture'));
  Object? field(String name) => logged().f[name]?.toJson();

  group('保存图片', () {
    testWidgets('a stored file goes straight to 已保存到相册', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      rig.arrive();
      await tester.pump();
      await tester.pump();
      expect(rig.saved, [File('/pictures/a.gif').path]);
      expect(find.text('已保存到相册'), findsOneWidget);
      await tester.pump(PictureActions.noticeAfter);
      expect(find.text('正在保存…'), findsNothing);
      expect(sink.events.where((event) => event.msg.startsWith('picture')), isEmpty);
      await _toastGone(tester);
    });

    testWidgets('a long one says 正在保存… meanwhile, a second tap asks for nothing, and it saves once', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump(PictureActions.noticeAfter);
      await tester.pump();
      expect(find.text('正在保存…'), findsOneWidget);
      await _toastGone(tester);

      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      expect(find.text('正在保存…'), findsOneWidget);
      unawaited(rig.actions.save(rig.viewer, _other));
      await tester.pump();
      expect(rig.fetched, [_picture.url, _other.url]);

      rig.arrive();
      await tester.pump();
      await tester.pump();
      expect(rig.saved, hasLength(1));
      expect(find.text('已保存到相册'), findsOneWidget);
      rig.arrive(_other);
      await _toastGone(tester);

      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      expect(rig.fetched, hasLength(3), reason: 'once it is done, the next tap asks again');
      rig.arrive();
      await _toastGone(tester);
      expect(rig.saved, hasLength(3));
    });

    testWidgets('closed meanwhile, the viewer leaves it to finish and say so', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      await rig.closeViewer(tester);
      await tester.pump(PictureActions.noticeAfter);
      await tester.pump();
      expect(find.text('正在保存…'), findsOneWidget);
      rig.arrive();
      await tester.pump();
      await tester.pump();
      expect(rig.saved, hasLength(1));
      expect(find.text('已保存到相册'), findsOneWidget);
      await _toastGone(tester);
    });

    testWidgets('kept out of Photos, it says so at once and downloads nothing', (tester) async {
      rig.access = () async => false;
      await rig.mount(tester);
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      await tester.pump();
      expect(find.text('请在系统设置中允许访问相册'), findsOneWidget);
      expect(rig.fetched, isEmpty);
      expect(rig.saved, isEmpty);
      expect(field('error'), 'refused');
      await _toastGone(tester);

      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      expect(rig.accessAsks, 2, reason: 'the next tap asks again');
      await _toastGone(tester);
    });

    testWidgets("while iOS asks, nothing is said or downloaded; 正在保存… comes once it may", (tester) async {
      final answer = Completer<bool>();
      rig.access = () => answer.future;
      await rig.mount(tester);
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump(PictureActions.noticeAfter * 5);
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      expect(find.byType(Text), findsNothing);
      expect(rig.fetched, isEmpty);
      expect(rig.accessAsks, 1, reason: 'the second tap asks nothing');

      answer.complete(true);
      await tester.pump();
      expect(rig.fetched, [_picture.url]);
      expect(find.byType(Text), findsNothing);
      await tester.pump(PictureActions.noticeAfter);
      await tester.pump();
      expect(find.text('正在保存…'), findsOneWidget);
      rig.arrive();
      await _toastGone(tester);
      expect(rig.saved, hasLength(1));
    });

    for (final (name, answer, toast, log, converted, errors) in [
      (
        'refused as it is and as a copy',
        _saved(saved: false, converted: true, errors: ['PHPhotosErrorDomain 3302', 'PHPhotosErrorDomain 3303']),
        '保存失败',
        'picture save failed',
        true,
        'PHPhotosErrorDomain 3302, PHPhotosErrorDomain 3303',
      ),
      (
        'refused, with no copy to try',
        _saved(saved: false, errors: ['PHPhotosErrorDomain 3302']),
        '保存失败',
        'picture save failed',
        false,
        'PHPhotosErrorDomain 3302',
      ),
      (
        'in as a converted copy',
        _saved(converted: true, errors: ['PHPhotosErrorDomain 3302']),
        '已保存到相册',
        'picture saved converted',
        true,
        'PHPhotosErrorDomain 3302',
      ),
    ]) {
      testWidgets('$name: $toast, and the log says why', (tester) async {
        rig.saveAnswer = () async => answer;
        await rig.mount(tester);
        unawaited(rig.actions.save(rig.viewer, _picture));
        await tester.pump();
        rig.arrive();
        await tester.pump();
        await tester.pump();
        expect(find.text(toast), findsOneWidget);
        expect(logged().msg, log);
        expect(field('converted'), converted);
        expect(field('errors'), errors);
        await _toastGone(tester);
      });
    }

    for (final (name, broken) in [
      ('asking', () => rig.access = () => Future.error(StateError('no channel'))),
      ('saving', () => rig.saveAnswer = () => Future.error(StateError('no channel'))),
    ]) {
      testWidgets('an error while $name says 保存失败', (tester) async {
        broken();
        await rig.mount(tester);
        unawaited(rig.actions.save(rig.viewer, _picture));
        await tester.pump();
        if (rig.fetched.isNotEmpty) rig.arrive();
        await tester.pump();
        await tester.pump();
        expect(find.text('保存失败'), findsOneWidget);
        expect(field('error'), 'StateError');
        await _toastGone(tester);
      });
    }

    testWidgets('a download that fails says 保存失败, logs its kind only, and can be tried again', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      rig.files[_picture.url]!.completeError(Exception('GET ${_picture.url}'));
      await tester.pump();
      await tester.pump();
      expect(find.text('保存失败'), findsOneWidget);
      final log = [for (final event in sink.events) '${event.msg} ${event.toJson()}'].join('\n');
      expect(log, contains('picture save failed'));
      expect(log, isNot(contains('secret-name')));
      await _toastGone(tester);

      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      rig.arrive();
      await _toastGone(tester);
      expect(rig.saved, hasLength(1));
    });

    testWidgets('off iOS there is no Photos: 保存失败, and nothing is downloaded', (tester) async {
      var fetched = 0;
      final actions = PictureActions(
        original: (_) async {
          fetched++;
          return File('a.gif');
        },
      );
      await rig.mount(tester);
      await actions.save(rig.viewer, _picture);
      await tester.pump();
      expect(find.text('保存失败'), findsOneWidget);
      expect(fetched, 0);
      await _toastGone(tester);
    });
  });

  group('分享', () {
    testWidgets('hands the original over with its type, from the tapped place', (tester) async {
      await rig.mount(tester);
      for (final (path, type) in [
        ('/p/a.gif', 'image/gif'),
        ('/p/a.JPG', 'image/jpeg'),
        ('/p/a.png', 'image/png'),
        ('/p/a.webp', 'image/webp'),
        ('/p/a.avif', 'image/avif'),
        ('/p/a', null),
      ]) {
        unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
        await tester.pump();
        rig.arrive(_picture, path);
        await tester.pump();
        await tester.pump();
        expect(rig.shared.removeLast(), (path, type, _tapped));
      }
      await tester.pump(PictureActions.noticeAfter);
      expect(find.text('正在加载…'), findsNothing);
    });

    testWidgets('a place the screen has turned away from is moved onto it', (tester) async {
      await rig.mount(tester);
      for (final from in [const Rect.fromLTWH(100, 580, 66, 67), const Rect.fromLTWH(100, 1100, 66, 67)]) {
        unawaited(rig.actions.share(rig.viewer, _picture, from: from));
        await tester.pump();
        rig.arrive();
        await tester.pump();
        await tester.pump();
        final origin = rig.shared.last.$3;
        expect(origin.isEmpty, isFalse);
        expect(origin.intersect(const Rect.fromLTWH(0, 0, 800, 600)), origin);
      }
    });

    testWidgets('a long one says 正在加载…; a second tap opens no second sheet; 保存图片 shares its download', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
      await tester.pump(PictureActions.noticeAfter);
      await tester.pump();
      expect(find.text('正在加载…'), findsOneWidget);
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tappedAgain));
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      expect(rig.fetched, hasLength(1));
      rig.arrive();
      await _toastGone(tester);
      expect(rig.shared.single.$3, _tappedAgain, reason: 'from the last place tapped');
      expect(rig.saved, hasLength(1));
    });

    testWidgets('a failure says 分享失败', (tester) async {
      rig.shareError = Exception('no sheet');
      await rig.mount(tester);
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
      await tester.pump();
      rig.arrive();
      await tester.pump();
      await tester.pump();
      expect(find.text('分享失败'), findsOneWidget);
      await _toastGone(tester);
    });

    testWidgets('a viewer closed meanwhile shares nothing and says nothing', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
      await tester.pump();
      await rig.closeViewer(tester);
      await tester.pump(PictureActions.noticeAfter);
      rig.arrive();
      await tester.pumpAndSettle();
      expect(rig.shared, isEmpty);
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('asked again from the picture opened anew, it opens over that one, from its place', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
      await tester.pump();
      await rig.closeViewer(tester);
      await rig.openViewer(tester);
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tappedAgain));
      await tester.pump();
      await tester.pump();
      expect(find.text('正在加载…'), findsOneWidget);
      expect(rig.fetched, hasLength(1), reason: 'one download');
      rig.arrive();
      await _toastGone(tester);
      expect(rig.shared.single.$3, _tappedAgain);

      unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
      await tester.pump();
      await rig.closeViewer(tester);
      await rig.openViewer(tester);
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tappedAgain));
      rig.files[_picture.url]!.completeError(Exception('refused'));
      await tester.pump();
      await tester.pump();
      expect(find.text('分享失败'), findsOneWidget, reason: 'the one still there hears of a failure');
      await _toastGone(tester);
    });

    testWidgets('another picture shared meanwhile, only that one opens, and a late failure says nothing', (
      tester,
    ) async {
      await rig.mount(tester);
      for (final fails in [false, true]) {
        rig.shared.clear();
        unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
        await tester.pump();
        unawaited(rig.actions.share(rig.viewer, _other, from: _tappedAgain));
        await tester.pump();
        rig.arrive(_other, '/pictures/b.gif');
        await _toastGone(tester);
        fails ? rig.files[_picture.url]!.completeError(Exception('refused')) : rig.arrive();
        await tester.pump();
        await tester.pump();
        expect(rig.shared.single.$1, '/pictures/b.gif');
        expect(find.text('分享失败'), findsNothing);
      }
    });

    testWidgets('the newest to ask gone, the one before it still opens', (tester) async {
      await rig.mount(tester);
      unawaited(rig.actions.share(rig.page, _picture, from: _tapped));
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tappedAgain));
      await tester.pump();
      await rig.closeViewer(tester);
      rig.arrive();
      await _toastGone(tester);
      expect(rig.shared.single.$3, _tapped);
    });

    testWidgets('dismissing the system sheet is no failure', (tester) async {
      final actions = PictureActions(
        original: (_) async => File('a.gif'),
        share: (file, {mimeType, required origin}) async => const ShareResult('', ShareResultStatus.dismissed),
      );
      await rig.mount(tester);
      await actions.share(rig.viewer, _picture, from: _tapped);
      await tester.pump();
      expect(find.text('分享失败'), findsNothing);
    });

    testWidgets("Windows' own share window is never opened", (tester) async {
      var fetched = 0;
      final actions = PictureActions(
        original: (_) async {
          fetched++;
          return File('a.gif');
        },
      );
      await rig.mount(tester);
      await actions.share(rig.viewer, _picture, from: _tapped);
      await tester.pump();
      expect(fetched, 0);
      expect(find.byType(Text), findsNothing);
    }, skip: !Platform.isWindows);
  });
}
