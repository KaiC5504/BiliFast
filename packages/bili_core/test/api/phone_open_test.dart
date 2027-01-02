import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/api/grpc_refusal.dart';
import 'package:bili_core/src/shared/protobuf_writer.dart';
import 'package:test/test.dart';

import 'fixtures.dart';
import 'phone_view_answer.dart';
import 'ticket_call_test.dart' show buvid, fingerprintId;

typedef _A = PhoneViewAnswer;

const _view = _A.method;
const _play = '/bilibili.app.playerunite.v1.Player/PlayViewUnite';
const _danmaku = '/bilibili.community.service.dm.v1.DM/DmSegMobile';
const _online = '/bilibili.app.playeronline.v1.PlayerOnline/PlayerOnline';
const _official = [_view, _play, _danmaku, _online];

const _webView = '/x/web-interface/wbi/view';
const _webRelated = '/x/web-interface/archive/related';
const _webPlay = '/x/player/wbi/playurl';
const _webDanmaku = '/x/v2/dm/web/seg.so';
const _webOnline = '/x/player/online/total';

/// The related list needs no signature, so it leaves first.
const _website = [_webRelated, _webView, _webPlay, _webDanmaku, _webOnline];

Uint8List _message(Map<int, Object?> fields) => ProtobufWriter.of(fields).data;

Uint8List _streams({bool preview = false}) => _message({
  1: _message({
    1: 80,
    3: 312000,
    5: _message({
      1: _message({1: 80, 3: '高清 1080P'}),
      2: _message({1: 'https://cdn.example.com/80.m4s', 3: 1000, 4: 7}),
    }),
    6: _message({1: 30280, 2: 'https://cdn.example.com/30280.m4s', 4: 100}),
  }),
  6: _message({2: _A.aid, 9: preview ? 1 : null}),
});

final _good = {
  _view: _A.page(),
  _play: _streams(),
  _danmaku: Uint8List(0),
  _online: _message({7: '53'}),
};

/// An answer of the iPhone app's server: [headers] beside [message], or a [status] without one.
HTTPResponse _answer(HTTPRequest request, Uint8List? message, {int status = 200, Map<String, String>? headers}) =>
    HTTPResponse(
      status: status,
      headers: headers ?? const {'grpc-status': '0'},
      body: message == null ? Uint8List(0) : GrpcFrame.encode(message),
      finalURL: request.url,
    );

Future<HTTPResponse> _never(HTTPRequest request) => Completer<HTTPResponse>().future;

final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  bool offline = false;

  /// By path; the good answer for one that isn't here.
  final official = <String, FutureOr<HTTPResponse> Function(HTTPRequest request)>{};
  final website = <String, String>{};

  /// The calls made since the last look, in order.
  List<String> take() {
    final paths = [
      for (final request in asked)
        if (_official.contains(request.url.path) || _website.contains(request.url.path)) request.url.path,
    ];
    asked.clear();
    return paths;
  }

  void all(FutureOr<HTTPResponse> Function(HTTPRequest request) answer) {
    for (final path in _official) {
      official[path] = answer;
    }
  }

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    final path = request.url.path;
    if (offline) throw const SocketException('made up');
    if (_good[path] case final good?) return await official[path]?.call(request) ?? _answer(request, good);
    final text =
        website[path] ??
        switch (path) {
          '/x/web-interface/nav' => Fixtures.navLoggedIn,
          _webView =>
            '{"code":0,"data":{"bvid":"${_A.bvid}","aid":${_A.aid},"title":"网页","owner":{"mid":4242},"pages":[]}}',
          _webRelated => '{"code":0,"data":[]}',
          _webPlay => Fixtures.playURLResume,
          _webOnline => '{"code":0,"data":{"total":"7"}}',
          _ => '',
        };
    return HTTPResponse(status: 200, headers: const {}, body: utf8.encode(text), finalURL: request.url);
  }
}

void main() {
  late _Http http;
  late MemorySink sink;
  late DateTime now;
  late BiliClient client;
  late List<Duration> waits;
  TicketStore? store;

  setUp(() {
    http = _Http();
    sink = MemorySink();
    now = DateTime.utc(2027, 1, 2, 12);
    waits = [];
    client =
        BiliClient(
            transport: http,
            cookies: CookieJar({'SESSDATA': 's', 'DedeUserID': '7', 'buvid3': 'b3', 'buvid4': 'b4'}),
            now: () => now,
            logger: Logger(session: 'test')..add(sink),
          )
          ..appBuvid = buvid
          ..appToken = AppToken(
            accessToken: 'MADE-UP-ACCESS',
            refreshToken: 'MADE-UP-REFRESH',
            mid: 7,
            expiresAt: DateTime.utc(2099),
            identity: OfficialIdentity.iphone,
          );
    client.ticketStore = store = TicketStore(
      client,
      fingerprintId: fingerprintId,
      saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
    );
  });

  /// Runs [body] with every wait noted and over as soon as nothing else is left to do.
  Future<T> hurried<T>(Future<T> Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, run) {
        final timer = parent.createTimer(zone, Duration.zero, () {
          waits.add(duration);
          run();
        });
        return timer;
      },
    ),
  );

  Future<VideoDetail> detail() => client.videoDetail(bvid: _A.bvid, source: PlaySource.related);
  Future<PlayURLInfo> play() => client.playURL(bvid: _A.bvid, cid: _A.cid, quality: 80, source: PlaySource.related);
  Future<Uint8List> danmaku() =>
      client.danmakuSegmentData(bvid: _A.bvid, cid: _A.cid, index: 1, source: PlaySource.related);
  Future<String> online() => client.onlineCount(aid: _A.aid, bvid: _A.bvid, cid: _A.cid);

  /// What [ask] failed with, null when it didn't.
  Future<Object?> failure(Future<Object?> ask) => ask.then<Object?>((_) => null, onError: (Object error) => error);

  /// A whole open as the page makes it, each call waited for only as the page does. Answers what each failed with: the
  /// view, the related list, then, once the view is there, the streams, the danmaku and the count.
  Future<List<Object?>> open() => hurried(() async {
    final first = await Future.wait([failure(detail()), failure(client.related(bvid: _A.bvid))]);
    if (first.first != null) return first;
    final streams = await failure(play());
    return [
      ...first,
      streams,
      ...await Future.wait([failure(danmaku()), failure(online())]),
    ];
  });

  const fine = [null, null, null, null, null];

  /// The waits that ended in a timeout.
  int timeouts() {
    final ended = waits.where((wait) => wait == BiliClientPhone.patience).length;
    waits.clear();
    return ended;
  }

  List<Map<String, Object?>> lines(String message) => [
    for (final event in sink.events)
      if (event.toJson() case final json when event.msg == message) json['f']! as Map<String, Object?>,
  ];

  test('an open that goes well asks the iPhone app\'s four calls and the website nothing', () async {
    expect(await open(), fine);
    expect(http.take(), _official);
    expect(timeouts(), 0);
  });

  const card = FeedCard(
    aid: _A.aid,
    bvid: _A.bvid,
    cid: _A.cid,
    title: '',
    cover: '',
    duration: 1,
    views: 0,
    danmaku: 0,
    ownerName: '',
    ownerMid: 1,
    reason: null,
    isVertical: false,
  );
  for (final (name, source) in [
    ("竖屏's feed", PlaySource.story(entry: PlaySource.search, entered: false)),
    ("推荐's card in place", PlaySource.recommendInline(card)),
  ]) {
    test('a play of $name asks only for its danmaku as the iPhone app', () async {
      await client.videoDetail(bvid: _A.bvid, source: source);
      await client.playURL(bvid: _A.bvid, cid: _A.cid, quality: 80, source: source);
      await client.danmakuSegmentData(bvid: _A.bvid, cid: _A.cid, index: 1, source: source);
      expect(http.take(), [_webView, _webPlay, _danmaku]);
    });
  }

  test('a play from nowhere asks the website alone', () async {
    await client.videoDetail(bvid: _A.bvid, source: null);
    await client.playURL(bvid: _A.bvid, cid: _A.cid, quality: 80, source: null);
    await client.danmakuSegmentData(bvid: _A.bvid, cid: _A.cid, index: 1, source: null);
    expect(http.take(), [_webView, _webPlay, _webDanmaku]);
  });

  group('risk control ends it:', () {
    String details(int code) => base64
        .encode(
          _message({
            1: 2,
            2: 'made up',
            3: _message({
              1: 'type.googleapis.com/bilibili.rpc.Status',
              2: _message({1: code, 2: 'made up'}),
            }),
          }),
        )
        .replaceAll('=', '');

    HTTPResponse Function(HTTPRequest) refused(Map<String, String> headers) =>
        (request) => _answer(request, null, headers: headers);

    for (final (name, answer, code) in <(String, HTTPResponse Function(HTTPRequest), int)>[
      ('HTTP 412', (request) => _answer(request, null, status: 412, headers: const {}), 412),
      ('the status -352', refused(const {'grpc-status': '-352'}), -352),
      ('the status -412', refused(const {'grpc-status': '-412'}), -412),
      ('a message that is the code', refused(const {'grpc-status': '2', 'grpc-message': '-352'}), -352),
      (
        'a message with words, escaped',
        refused(const {'grpc-status': '2', 'grpc-message': '%E9%A3%8E%E6%8E%A7%2D412: MADE-UP-WORDS'}),
        -412,
      ),
      ('a message with a broken escape', refused(const {'grpc-status': '2', 'grpc-message': '100%: -352'}), -352),
      (
        'the details of a general status',
        refused({'grpc-status': '2', 'grpc-status-details-bin': details(-352)}),
        -352,
      ),
      ('no status but the message', refused(const {'grpc-message': '-352'}), -352),
      ('the answer\'s own error field', (request) => _answer(request, _message({8: -352})), -352),
    ]) {
      test('$name, on the view', () async {
        http.official[_view] = answer;
        final error = BiliError.riskControl(code);
        expect(await open(), [error, error]);
        expect(http.take(), [_view], reason: 'nothing else is asked, the website neither');
        expect(store!.current(), isNull, reason: 'the ticket may be at fault');
        expect(lines('phone call given up'), [
          {'call': 'all', 'why': 'risk control'},
        ]);
        expect('${[for (final event in sink.events) event.toJson()]}', isNot(contains('MADE-UP')));

        http.official.clear();
        now = now.add(const Duration(hours: 1));
        expect(await open(), fine);
        expect(http.take(), _website, reason: 'the user tried again');
        expect(lines('phone call given up'), hasLength(1));
      });
    }

    for (final (name, late) in <(String, FutureOr<HTTPResponse> Function(HTTPRequest))>[
      ('with HTTP 500', (request) => _answer(request, null, status: 500, headers: const {})),
      ('with no answer', (request) => throw const SocketException('made up')),
      ('by leaving the video to the website', (request) => _answer(request, _streams(preview: true))),
    ]) {
      test('a call out beside the refused one that then fails $name is not passed on to the website', () async {
        final hold = Completer<void>();
        http.official[_play] = (request) async {
          await hold.future;
          return late(request);
        };
        http.official[_view] = refused(const {'grpc-status': '-352'});
        final streams = failure(play());
        await pumpEventQueue();
        expect(await failure(detail()), const BiliError.riskControl(-352));
        hold.complete();
        expect(await streams, const BiliError.riskControl(-352));
        expect(http.take(), [_play, _view]);

        http.official.clear();
        expect(await failure(play()), isNull);
        expect(http.take(), [_webPlay], reason: 'asked after the refusal');
      });
    }

    test('a call out beside the refused one that times out is not passed on to the website', () async {
      http.official[_play] = _never;
      http.official[_view] = refused(const {'grpc-status': '-352'});
      const refusal = BiliError.riskControl(-352);
      expect(await hurried(() => Future.wait([failure(play()), failure(detail())])), [refusal, refusal]);
      expect(timeouts(), 1);
      expect(http.take(), unorderedEquals([_play, _view]));
    });

    test('a call out beside the refused one keeps the answer that comes', () async {
      final hold = Completer<void>();
      http.official[_play] = (request) async {
        await hold.future;
        return _answer(request, _streams());
      };
      http.official[_view] = refused(const {'grpc-status': '-352'});
      final streams = play();
      await pumpEventQueue();
      expect(await failure(detail()), const BiliError.riskControl(-352));
      hold.complete();
      expect((await streams).dash, isNotNull);
      expect(http.take(), [_play, _view]);
    });

    test('BiliError.isRiskControl knows each refusal, and nothing else', () {
      const api = BiliError.api;
      expect(
        [
          const BiliError.riskControl(412),
          const BiliError.riskControl(-352),
          const BiliError.http(412),
          api(code: -352, message: ''),
          api(code: -412, message: ''),
        ].where((error) => !error.isRiskControl),
        isEmpty,
      );
      expect(
        [
          const BiliError.http(500),
          api(code: -404, message: ''),
          api(code: -101, message: ''),
          const BiliError.network('TimeoutException'),
          BiliError.noAppToken,
        ].where((error) => error.isRiskControl),
        isEmpty,
      );
    });

    test('on the streams, whose website is not asked for them; what follows asks the website', () async {
      http.official[_play] = refused(const {'grpc-status': '-352'});
      expect(await open(), [null, null, const BiliError.riskControl(-352), null, null]);
      expect(http.take(), [_view, _play, _webDanmaku, _webOnline]);
    });

    test('a refusal that comes after the wait still gives up every call', () async {
      final late = Completer<HTTPResponse>();
      late HTTPRequest sent;
      http.official[_view] = (request) {
        sent = request;
        return late.future;
      };
      expect(await open(), fine);
      late.complete(_answer(sent, null, status: 412, headers: const {}));
      await pumpEventQueue();
      http.take();
      now = now.add(const Duration(hours: 1));
      await open();
      expect(http.take(), _website);
    });

    test('other refusals are not risk control\'s, and the website is asked', () async {
      for (final headers in const [
        {'grpc-status': '5', 'grpc-message': '-404'},
        {'grpc-status': '2', 'grpc-message': '-4120'},
        {'grpc-status': '2', 'grpc-message': 'made-up9-412'},
        {'grpc-status': '2', 'grpc-message': '412'},
        {'grpc-status': '2', 'grpc-status-details-bin': 'not base64!'},
        {'grpc-status': '2', 'grpc-status-details-bin': '/w'},
        <String, String>{},
      ]) {
        expect(GrpcRefusal.riskControl(headers), isNull, reason: '$headers');
      }
      http.official[_view] = refused(const {'grpc-status': '5', 'grpc-message': '-404'});
      expect(await open(), fine);
      expect(http.take(), [_view, _webRelated, _webView, _play, _danmaku, _online]);
    });
  });

  group('a silent server:', () {
    test('costs one wait an open, is left alone for a minute, and is given up at the third timeout', () async {
      http.all(_never);
      expect(await open(), fine);
      expect(timeouts(), 1);
      expect(http.take(), [_view, _webRelated, _webView, _webPlay, _webDanmaku, _webOnline]);

      now = now.add(const Duration(seconds: 59));
      expect(await open(), fine);
      expect(timeouts(), 0);
      expect(http.take(), _website);

      for (var i = 0; i < 2; i++) {
        now = now.add(const Duration(minutes: 1));
        expect(await open(), fine);
        expect(timeouts(), 1);
        expect(http.take(), [_view, _webRelated, _webView, _webPlay, _webDanmaku, _webOnline]);
      }
      expect(lines('phone call given up'), [
        {'call': 'all', 'why': 'timeouts'},
      ]);

      http.official.clear();
      now = now.add(const Duration(hours: 1));
      expect(await open(), fine);
      expect(http.take(), _website);
      expect(lines('phone call given up'), hasLength(1));
    });

    test('the timeouts count together whichever call ran into them, and an answer starts them again', () async {
      Future<void> silent(String path, Future<Object?> Function() ask) async {
        http.official[path] = _never;
        await hurried(ask);
        http.official.clear();
        now = now.add(const Duration(minutes: 1));
      }

      await silent(_play, play);
      await silent(_online, online);
      await online();
      expect(lines('phone call given up'), isEmpty);
      await silent(_play, play);
      await silent(_online, online);
      expect(lines('phone call given up'), isEmpty);
      await silent(_danmaku, danmaku);
      expect(lines('phone call given up'), [
        {'call': 'all', 'why': 'timeouts'},
      ]);
      http.take();
      await detail();
      expect(http.take(), [_webView]);
    });

    test('calls out together when it went silent ran into one silence', () async {
      http.all(_never);
      await hurried(() => Future.wait([play(), danmaku(), online()]));
      expect(http.take().take(3), [_play, _danmaku, _online]);
      expect(lines('phone call given up'), isEmpty);
      http.official.clear();
      expect(await open(), fine);
      expect(http.take(), _website);
      now = now.add(const Duration(minutes: 1));
      expect(await open(), fine);
      expect(http.take(), _official);
    });

    test('after the minute one call is tried while the others keep to the website', () async {
      http.official[_view] = _never;
      await open();
      http.take();
      now = now.add(const Duration(minutes: 1));
      final hold = Completer<HTTPResponse>();
      late HTTPRequest sent;
      http.official[_play] = (request) {
        sent = request;
        return hold.future;
      };
      final trial = play();
      await danmaku();
      expect(http.take(), [_play, _webDanmaku]);
      hold.complete(_answer(sent, _streams()));
      await trial;
      await danmaku();
      expect(http.take(), [_danmaku]);
    });

    test('a clock moved back does not stretch the minute', () async {
      http.official[_view] = _never;
      await open();
      http
        ..official.clear()
        ..take();
      now = now.subtract(const Duration(days: 1));
      await open();
      expect(http.take(), _official);
    });

    test('is one even when the website turns the video down', () async {
      http
        ..all(_never)
        ..website[_webView] = '{"code":-404,"message":"made up"}';
      expect((await open()).first, isA<BiliAPIError>());
      http.take();
      await online();
      expect(http.take(), [_webOnline]);
    });
  });

  test('a connection that can not be made is left alone for a minute too', () async {
    http.all((request) => throw const SocketException('made up'));
    expect(await open(), fine);
    expect(http.take(), [_view, _webRelated, _webView, _webPlay, _webDanmaku, _webOnline]);
    expect(lines('phone call failed').single, containsPair('error', endsWith('SocketException')));
    http.official.clear();
    now = now.add(const Duration(seconds: 59));
    await open();
    expect(http.take(), _website);
    now = now.add(const Duration(seconds: 1));
    await open();
    expect(http.take(), _official);
  });

  test('with no network at all nothing is counted', () async {
    for (var i = 0; i < 4; i++) {
      http.offline = true;
      expect(await open(), everyElement(isA<BiliNetworkError>()));
      expect(http.asked.first.url.path, _view);
      http
        ..offline = false
        ..asked.clear();
    }
    expect(await open(), fine);
    expect(http.take(), _official);
  });

  test('a preview is left to the website, whose own error is the page\'s, and is no failure of the call', () async {
    http
      ..official[_play] = ((request) => _answer(request, _streams(preview: true)))
      ..website[_webPlay] = '{"code":87007,"message":"made up"}';
    for (var i = 0; i < 4; i++) {
      expect(await open(), [null, null, const BiliError.api(code: 87007, message: 'made up'), null, null]);
      expect(http.take(), [_view, _play, _webPlay, _danmaku, _online]);
    }
    expect(lines('phone call left to the website'), hasLength(4));
    expect(
      lines('phone call left to the website').first,
      allOf(containsPair('call', 'play'), containsPair('why', 'a preview')),
    );
    expect(lines('phone call failed'), isEmpty);
  });

  test('the log says why a call failed in the app\'s own words, and once that it was given up', () async {
    for (final (path, message, why) in <(String, Uint8List, String)>[
      (
        _view,
        _message({
          2: _message({1: _A.aid, 10: 'MADE-UP'}),
        }),
        'missing uploader',
      ),
      (
        _play,
        _message({
          1: _message({1: 80, 2: 'MADE-UP'}),
        }),
        'no video',
      ),
      (_online, _message({1: 'MADE-UP'}), 'player online: no count'),
    ]) {
      http.official[path] = (request) => _answer(request, message);
      await open();
      expect(lines('phone call failed').last, containsPair('why', why));
    }
    for (var i = 0; i < 4; i++) {
      await open();
    }
    expect(lines('phone call given up'), [
      for (final call in ['view', 'play', 'online']) {'call': call, 'why': 'failures'},
    ]);
    expect('${[for (final event in sink.events) event.toJson()]}', isNot(contains('MADE-UP')));
  });
}
