import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/offline/auto/fav_auto_cache.dart';
import 'package:bilifast/offline/auto/fav_auto_cache_store.dart';
import 'package:bilifast/offline/fake_offline_library.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auto_cache_support.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late FakeAutoCacheApi api;
  late FakeOfflineLibrary library;
  late OfflinePrefs prefs;
  late TestEnvironment environment;
  late FavAutoCacheStore store;
  late DateTime clock;
  late bool? cellular;
  late MemorySink sink;
  late Logger logger;

  setUp(() {
    api = FakeAutoCacheApi();
    library = FakeOfflineLibrary();
    prefs = OfflinePrefs.memory(autoCacheFavourites: true);
    environment = TestEnvironment();
    clock = DateTime(2026, 11, 30, 12);
    cellular = false;
    sink = MemorySink();
    logger = Logger(session: 'test')..add(sink);
    store = FavAutoCacheStore.memory(logger: logger);
  });

  FavAutoCache make({bool start = true, Future<void>? ready}) {
    final cache = FavAutoCache(
      api: api,
      library: library,
      prefs: prefs,
      environment: environment,
      store: store,
      onCellular: () async => cellular,
      now: () => clock,
      logger: logger,
    );
    addTearDown(cache.dispose);
    if (start) cache.start(ready: ready);
    return cache;
  }

  List<int> queuedAids() => {
    for (final batch in library.enqueued)
      for (final part in batch.parts) part.aid,
  }.toList();

  void backToApp() {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
  }

  /// The switch was on at some earlier launch, which saw [aids] on 视频.
  void baselined(List<int> aids) {
    store.baseline(1, aids);
    for (final aid in aids.reversed) {
      api.favourite(aid);
    }
  }

  group('the baseline', () {
    test('the first sync notes what 视频 lists and queues nothing', () async {
      api
        ..favourite(1001)
        ..favourite(1002);
      final cache = make();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);
      expect(library.enqueued, isEmpty);
      expect(store.baselined(1), isTrue);
      expect(store.seen(1, 1001) && store.seen(1, 1002), isTrue);
    });

    test('waits for the library to start before asking anything', () async {
      final started = Completer<void>();
      final cache = make(ready: started.future);
      await pumpEventQueue();
      expect(api.calls, isEmpty);
      started.complete();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);
    });

    test('logged out it asks nothing; the login syncs', () async {
      environment = TestEnvironment(account: const LoggedOut(), mid: null);
      final cache = make();
      await cache.settle();
      expect(api.calls, isEmpty);

      environment.set(loggedIn, mid: 1);
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);
    });

    test('switched off then on, it starts again from then', () async {
      baselined([1001]);
      final cache = make();
      await cache.settle();
      api.favourite(1002);
      await prefs.setAutoCacheFavourites(false);
      expect(store.baselined(1), isFalse);
      expect(store.seen(1, 1001), isFalse);

      await prefs.setAutoCacheFavourites(true);
      await cache.settle();
      expect(library.enqueued, isEmpty, reason: '1002 came while the switch was off');
      expect(store.baselined(1), isTrue);

      api.favourite(1003);
      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      expect(queuedAids(), [1003]);
    });

    test('switched on, the sync goes out at once and the tab is asked only once', () async {
      prefs = OfflinePrefs.memory();
      final cache = make();
      await cache.settle();
      expect(api.calls, isEmpty, reason: 'off: nothing asked');

      await prefs.setAutoCacheFavourites(true);
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);
      api.favourite(1001);
      await prefs.setAutoCacheFavourites(false);
      await prefs.setAutoCacheFavourites(true);
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest', 'latest']);
    });
  });

  group('a later sync', () {
    test('queues only the new ones, oldest first, at most 10, the rest the next time', () async {
      baselined([1000]);
      for (var aid = 1001; aid <= 1012; aid++) {
        api.favourite(aid);
      }
      final cache = make();
      await cache.settle();
      expect(queuedAids(), [for (var aid = 1001; aid <= 1010; aid++) aid]);
      expect(api.calls.where((call) => call.startsWith('video ')), hasLength(10));
      expect(store.waiting(1).map((entry) => entry.aid), [1011, 1012]);

      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      expect(queuedAids(), [for (var aid = 1001; aid <= 1012; aid++) aid]);
      expect(store.waiting(1), isEmpty);
    });

    test('each video takes every part, at the sheet\'s default quality, in the first folder holding it', () async {
      baselined([1000]);
      api.favourite(1001, parts: 3, folders: [31, 32]);
      final cache = make();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest', 'folders 1001', 'video 1001']);
      expect(library.enqueued, hasLength(1));
      final batch = library.enqueued.single;
      expect(batch.quality, isNull, reason: 'the best the account gets, as the 缓存 sheet opens on');
      expect(batch.parts.map((part) => part.cid), [10011, 10012, 10013]);
      expect(batch.parts.map((part) => part.partTitle), ['第1话', '第2话', '第3话']);
      expect(batch.parts.map((part) => part.favFolder).toSet(), {const OfflineFavFolder(id: 31, title: '默认收藏夹')});
    });

    test('older favourites moving up into the first page are never queued', () async {
      api.pageSize = 3;
      for (var aid = 1001; aid <= 1004; aid++) {
        api.favourite(aid);
      }
      final cache = make();
      await cache.settle();
      expect(store.seen(1, 1001), isFalse, reason: 'on the second page at the baseline');

      api
        ..unfavourite(1004)
        ..unfavourite(1003)
        ..favourite(1005);
      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      expect(queuedAids(), [1005]);
      expect(store.seen(1, 1001), isTrue);
      expect(api.calls.where((call) => call.endsWith('1001')), isEmpty);
    });

    test(
      'when the baseline saw all of 视频, everything unseen is new, even with nothing seen left on the page',
      () async {
        api.favourite(1001);
        final cache = make();
        await cache.settle();
        api
          ..unfavourite(1001)
          ..favourite(1002)
          ..favourite(1003);
        clock = clock.add(const Duration(minutes: 11));
        backToApp();
        await cache.settle();
        expect(queuedAids(), [1002, 1003]);
      },
    );

    test('a removed video is skipped and marked seen, asking nothing about it', () async {
      baselined([1000]);
      api
        ..favourite(1001, invalid: true)
        ..favourite(1002);
      final cache = make();
      await cache.settle();
      expect(queuedAids(), [1002]);
      expect(api.calls.where((call) => call.endsWith('1001')), isEmpty);
      expect(store.seen(1, 1001), isTrue);
      expect(store.waiting(1), isEmpty);
    });

    test('a video the view says is gone is dropped and the rest go on', () async {
      baselined([1000]);
      api
        ..favourite(1001)
        ..favourite(1002);
      api.failures['video 1001'] = const BiliError.api(code: 62002, message: '稿件不可见');
      final cache = make();
      await cache.settle();
      expect(queuedAids(), [1002]);
      expect(store.waiting(1), isEmpty);
      expect(store.seen(1, 1001), isTrue);
    });

    test('a video no folder holds any more is dropped', () async {
      baselined([1000]);
      api.favourite(1001, folders: const []);
      final cache = make();
      await cache.settle();
      expect(library.enqueued, isEmpty);
      expect(api.calls, isNot(contains('video 1001')));
      expect(store.waiting(1), isEmpty);
    });

    test('a lost connection leaves the rest for the next sync, asked again then', () async {
      baselined([1000]);
      api
        ..favourite(1001)
        ..favourite(1002);
      api.failures['video 1001'] = const BiliError.network('SocketException');
      final cache = make();
      await cache.settle();
      expect(library.enqueued, isEmpty);
      expect(api.calls.where((call) => call.startsWith('video ')), ['video 1001'], reason: 'nothing asked after it');
      expect(store.waiting(1).map((entry) => entry.aid), [1001, 1002]);

      api.failures.clear();
      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      expect(queuedAids(), [1001, 1002]);
    });

    test('a favourite an answer keeps refusing is given up after three syncs', () async {
      baselined([1000]);
      api.favourite(1001);
      api.failures['video 1001'] = const BiliError.api(code: -400, message: '请求错误');
      final cache = make();
      await cache.settle();
      for (var i = 0; i < 2; i++) {
        clock = clock.add(const Duration(minutes: 11));
        backToApp();
        await cache.settle();
      }
      expect(api.calls.where((call) => call == 'video 1001'), hasLength(3));
      expect(store.waiting(1), isEmpty);

      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      expect(api.calls.where((call) => call == 'video 1001'), hasLength(3));
    });

    test('the switch going off mid-sync stops the queueing; what was queued stays', () async {
      baselined([1000]);
      api
        ..favourite(1001)
        ..favourite(1002);
      final hold = api.holds['video'] = Completer<void>();
      final cache = make();
      await pumpEventQueue();
      expect(api.calls.last, 'video 1001');
      await prefs.setAutoCacheFavourites(false);
      hold.complete();
      await cache.settle();
      expect(library.enqueued, isEmpty);
      expect(api.calls.where((call) => call.startsWith('video ')), ['video 1001']);
    });
  });

  group('returns', () {
    test('a return syncs at most once per 10 minutes', () async {
      baselined([1000]);
      final cache = make();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);

      clock = clock.add(const Duration(minutes: 5));
      backToApp();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);

      clock = clock.add(const Duration(minutes: 6));
      backToApp();
      backToApp();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest', 'latest']);
    });
  });

  group('Wi-Fi only', () {
    test('off Wi-Fi new favourites wait, and the next sync on Wi-Fi queues them', () async {
      baselined([1000]);
      api.favourite(1001);
      cellular = true;
      final cache = make();
      await cache.settle();
      expect(library.enqueued, isEmpty);
      expect(api.calls, ['videosTab', 'latest'], reason: 'nothing asked about the video off Wi-Fi');
      expect(store.waiting(1).map((entry) => entry.aid), [1001]);

      cellular = false;
      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      expect(queuedAids(), [1001]);
    });

    test('an unknown network counts as maybe mobile data', () async {
      baselined([1000]);
      api.favourite(1001);
      cellular = null;
      final cache = make();
      await cache.settle();
      expect(library.enqueued, isEmpty);
    });

    test('with 仅Wi-Fi off, mobile data queues; turning it off queues what waits', () async {
      baselined([1000]);
      api.favourite(1001);
      cellular = true;
      final cache = make();
      await cache.settle();
      expect(library.enqueued, isEmpty);

      await prefs.setAutoCacheWifiOnly(false);
      await cache.settle();
      expect(queuedAids(), [1001]);
    });
  });

  group('account safety', () {
    test('risk control holds every sync for 6 hours', () async {
      baselined([1000]);
      api.failures['latest'] = const BiliError.api(code: -352, message: '风控校验失败');
      final cache = make();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);
      api.failures.clear();
      api.favourite(1001);

      clock = clock.add(const Duration(hours: 5, minutes: 59));
      backToApp();
      await cache.settle();
      await prefs.setAutoCacheWifiOnly(false);
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);

      clock = clock.add(const Duration(minutes: 2));
      backToApp();
      await cache.settle();
      expect(queuedAids(), [1001]);
    });

    test('an HTTP 412 holds as well', () async {
      baselined([1000]);
      api.failures['videosTab'] = const BiliError.http(412);
      final cache = make();
      await cache.settle();
      clock = clock.add(const Duration(hours: 1));
      backToApp();
      await cache.settle();
      expect(api.calls, ['videosTab']);
    });

    test('-101 stops every sync until a login', () async {
      baselined([1000]);
      api.failures['latest'] = const BiliError.api(code: -101, message: '账号未登录');
      final cache = make();
      await cache.settle();
      api.failures.clear();
      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);

      environment.logins.value++;
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest', 'latest']);
    });

    test('one sync at a time: a sync asked while one runs answers with it', () async {
      final hold = api.holds['latest'] = Completer<void>();
      final cache = make();
      await pumpEventQueue();
      final again = cache.sync(force: true);
      final more = cache.sync(force: true);
      hold.complete();
      await Future.wait([again, more]);
      await cache.settle();
      expect(api.calls, ['videosTab', 'latest']);
    });

    test('a logout mid-sync stops it', () async {
      baselined([1000]);
      api.favourite(1001);
      final hold = api.holds['folders'] = Completer<void>();
      final cache = make();
      await pumpEventQueue();
      environment.set(const LoggedOut());
      hold.complete();
      await cache.settle();
      expect(library.enqueued, isEmpty);
      expect(api.calls, isNot(contains('video 1001')));
    });

    test('nothing before start', () async {
      api.favourite(1001);
      final cache = make(start: false);
      cache.favourited(mid: 1, aid: 1001, folder: const OfflineFavFolder(id: 32, title: '二乃'), confirmed: true);
      await cache.sync(force: true);
      await pumpEventQueue();
      expect(api.calls, isEmpty);
      expect(library.enqueued, isEmpty);
    });
  });

  group('the log', () {
    test('carries counts and ids only: no titles, folder names or errors\' text', () async {
      baselined([1000]);
      api
        ..favourite(1001, folders: [32])
        ..favourite(1002, invalid: true)
        ..favourite(1003)
        ..favourite(1004);
      api.failures['video 1003'] = const BiliError.api(code: 62002, message: '稿件不可见');
      api.failures['video 1004'] = const BiliError.api(
        code: -400,
        message: '请求错误 https://api.bilibili.com/x?SESSDATA=x',
      );
      final cache = make();
      await cache.settle();
      api.failures['latest'] = const BiliError.api(code: -352, message: '风控校验失败');
      clock = clock.add(const Duration(minutes: 11));
      backToApp();
      await cache.settle();
      cache.favourited(mid: 1, aid: 1001, folder: const OfflineFavFolder(id: 32, title: '二乃'), confirmed: true);
      await cache.settle();

      final lines = [
        for (final event in sink.events)
          if (event.msg.startsWith('fav auto cache')) event,
      ];
      expect(lines.map((event) => event.msg).toSet(), containsAll(['fav auto cache sync', 'fav auto cache queued']));
      final allowed = RegExp(
        r'^(BV\w+|api -?\d+|http \d+|network \w+|list|tab|folders|view|gone|refused|not held|'
        r'no parts|login)$',
      );
      for (final event in lines) {
        for (final MapEntry(:key, :value) in event.f.entries) {
          switch (value) {
            case LogInt() || LogBool():
              break;
            case LogString(:final value):
              expect(allowed.hasMatch(value), isTrue, reason: '${event.msg} $key: $value');
            default:
              fail('${event.msg} $key: $value');
          }
        }
      }
      final text = [for (final event in sink.events) '${event.toJson()}'].join();
      for (final secret in ['标题', '二乃', '默认收藏夹', '稿件不可见', '请求错误', 'SESSDATA', 'https']) {
        expect(text, isNot(contains(secret)));
      }
    });
  });
}
