import 'dart:async';
import 'dart:io';

import 'package:bili_core/api.dart' show CommentPicture;
import 'package:bili_core/devlog.dart';
import 'package:bilifast/comments/picture_actions.dart';
import 'package:bilifast/shared/ios/picture_api.g.dart' show PictureSave;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

const _picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/secret-name.gif', width: 400, height: 300);
const _other = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/other.gif', width: 400, height: 300);
const _tapped = Rect.fromLTWH(155, 400, 66, 67);

/// Actions over made-up files: each picture's answer waits for [files] to have one.
final class _Rig {
  final fetched = <String>[];
  final files = <String, Completer<File>>{};
  final shared = <(String, String?, Rect)>[];
  final saved = <String>[];
  Object? shareError;
  Future<PictureSave> Function() saveAnswer = () async => PictureSave.saved;

  late final actions = PictureActions(
    original: (picture) {
      fetched.add(picture.url);
      return (files[picture.url] = Completer<File>()).future;
    },
    share: (file, {mimeType, required origin}) async {
      if (shareError case final error?) throw error;
      shared.add((file.path, mimeType, origin));
    },
    save: (path) {
      saved.add(path);
      return saveAnswer();
    },
  );

  late BuildContext viewer;
  final _shown = ValueNotifier(true);

  Future<void> mount(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: ValueListenableBuilder(
        valueListenable: _shown,
        builder: (context, shown, _) => shown
            ? Builder(
                builder: (context) {
                  viewer = context;
                  return const SizedBox.expand();
                },
              )
            : const SizedBox.shrink(),
      ),
    ),
  );

  Future<void> closeViewer(WidgetTester tester) async {
    _shown.value = false;
    await tester.pump();
    expect(viewer.mounted, isFalse);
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

    for (final (name, answer, toast) in [
      ('refused', () async => PictureSave.refused, '请在系统设置中允许访问相册'),
      ('failed', () async => PictureSave.failed, '保存失败'),
      ('thrown', () => Future<PictureSave>.error(StateError('no channel')), '保存失败'),
    ]) {
      testWidgets('$name says $toast', (tester) async {
        rig.saveAnswer = answer;
        await rig.mount(tester);
        unawaited(rig.actions.save(rig.viewer, _picture));
        await tester.pump();
        rig.arrive();
        await tester.pump();
        await tester.pump();
        expect(find.text(toast), findsOneWidget);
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
      unawaited(rig.actions.share(rig.viewer, _picture, from: _tapped));
      unawaited(rig.actions.save(rig.viewer, _picture));
      await tester.pump();
      expect(rig.fetched, hasLength(1));
      rig.arrive();
      await _toastGone(tester);
      expect(rig.shared, hasLength(1));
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
