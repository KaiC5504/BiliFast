import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/shared/protobuf_message.dart';

import 'fake_http.dart';
import 'fixtures.dart';
import 'phone_view_answer.dart';

/// Made-up `SearchAll` and `DefaultWords` answers, and an iPhone to ask for them.
abstract final class PhoneSearchAnswer {
  static const searchPath = '/bilibili.polymer.app.search.v1.Search/SearchAll';
  static const defaultPath = '/bilibili.app.interface.v1.Search/DefaultWords';
  static const squarePath = '/x/v2/search/square';
  static const spiPath = '/x/frontend/finger/spi';

  /// What the website's calls and the iPhone app's (in capitals) are called in a test's list; the signing keys' own
  /// call is left out of it.
  static const names = {
    searchPath: 'SEARCH',
    defaultPath: 'WORD',
    squarePath: 'SQUARE',
    spiPath: 'cookies',
    '/x/web-interface/wbi/search/all/v2': 'all',
    '/x/web-interface/wbi/search/type': 'type',
    '/x/web-interface/wbi/search/default': 'word',
    '/x/v2/search/trending/ranking': 'hot',
    '/x/v2/search/recommend': 'discovery',
  };

  static (int, Object) video(int aid, {String track = 'TRACK-A', List<(int, Object)> also = const []}) => (
    4,
    <(int, Object)>[
      (1, 'bilibili://video/$aid'), (2, '$aid'), (3, 'av'), (5, 1), (6, track), //
      (
        37,
        <(int, Object)>[
          (1, '第$aid个<em class="keyword">测试</em>&amp;视频'), (2, '//i0.hdslb.com/bfs/archive/$aid.jpg'), //
          (
            6,
            <(int, Object)>[
              (2, <(int, Object)>[(1, avToBv(aid)), (2, 500 + aid)]),
            ],
          ),
          (8, 12000), (9, 34), (10, '测试UP'), (12, '1:02:03'), (14, 4242), //
          (22, 'http://i0.hdslb.com/bfs/face/made-up.jpg'), (23, 1760000000), //
          ...also,
        ],
      ),
    ],
  );

  /// An ad (25), the uploader on top (23), a post (42) or suggested words (52).
  static (int, Object) other(int card) => (
    4,
    <(int, Object)>[
      (2, '90000009'), (3, 'made-up'), (6, 'TRACK-A'), //
      (card, <(int, Object)>[(1, '测试广告')]),
    ],
  );

  static Uint8List page(List<(int, Object)> rows, {String next = '', String track = 'TRACK-A'}) =>
      PhoneViewAnswer.message([
        (1, '测试'), (2, track), ...rows, //
        (11, <(int, Object)>[if (next.isNotEmpty) (1, next)]),
      ]);

  static final word = PhoneViewAnswer.message(const [
    (1, 'WORD-TRACK'), (3, '默认词 ·2小时前更新'), (4, '默认词'), //
  ]);

  static (int, Uint8List) framed(Uint8List message) => (200, GrpcFrame.encode(message));

  static String webVideos(List<int> aids, {int page = 1, int pages = 9}) {
    final rows = [
      for (final aid in aids) '{"type":"video","aid":$aid,"bvid":"${avToBv(aid)}","title":"网页$aid","duration":"1:0"}',
    ].join(',');
    return '{"code":0,"data":{"page":$page,"numPages":$pages,"result":[{"result_type":"video","data":[$rows]}]}}';
  }

  static String square({String hot = _hot, String discovery = _found}) =>
      '{"code":0,"data":[{"type":"trending","data":{"list":[$hot]}},{"type":"history"},'
      '{"type":"recommend","data":{"list":[$discovery]}}]}';
  static const _hot = '{"keyword":"热一","show_name":"热一展示","icon":"http://i0.hdslb.com/hot.png"},{"keyword":"热二"}';
  static const _found = '{"keyword":"发现一","show_name":"发现一","recommend_reason":"昨天更新"}';

  /// A client that asks as the iPhone app over [http], without the website's fingerprint cookies yet.
  static BiliClient client(FakeHTTP http, {LogSink? log, OfficialIdentity identity = OfficialIdentity.iphone}) {
    http.routes['/x/web-interface/nav'] = (200, Fixtures.navLoggedOut);
    http.routes[spiPath] = (200, Fixtures.spi);
    final logger = Logger(session: 'test');
    if (log != null) logger.add(log);
    final client = BiliClient(transport: http, cookies: CookieJar(), now: () => testNow, logger: logger)
      ..appBuvid = 'YMADEUP'
      ..appToken = AppToken(
        accessToken: 'MADE-UP-ACCESS',
        refreshToken: 'MADE-UP-REFRESH',
        mid: 7,
        expiresAt: DateTime.utc(2099),
        identity: identity,
      );
    client.ticketStore = TicketStore(
      client,
      fingerprintId: 'MADE-UP-FINGERPRINT',
      saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
    );
    return client;
  }

  /// Every search request [http] got, by its name in [names].
  static List<String> asked(FakeHTTP http) => [
    for (final request in http.requests)
      if (request.url.path != '/x/web-interface/nav') names[request.url.path] ?? request.url.path,
  ];

  static ProtobufMessage sent(HTTPRequest request) => ProtobufMessage(GrpcFrame.decode(request.body!));
}
