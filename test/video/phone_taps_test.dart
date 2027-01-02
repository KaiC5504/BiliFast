import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/shared/protobuf_message.dart';
import 'package:bilifast/comments/comments_model.dart';
import 'package:bilifast/video/actions/video_actions.dart';
import 'package:bilifast/video/page_api.dart';
import 'package:bilifast/video/page_details_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../playback/phone_streams.dart';
import '../support/fake_player_session.dart';

const _bv = 'BV1Dm4y1A7aa';
const _aid = 900000001;
const _source = PlaySource(fromSpmid: 'tm.recommend.0.0', from: '7', trackId: 'TRACK-SENT');
final _vertical = PlaySource.story(entry: _source, entered: true);

const _follow = '/bilibili.relation.interface.v1.RelationInterface/ModifyRelation';
const _webFollow = '/x/relation/modify';
const _batch = '/x/v3/fav/resource/batch-deal';
const _unfavAll = '/x/v3/fav/resource/unfav-all';
const _commentLike = '/x/v2/reply/action';
const _folders = '/x/v3/fav/folder/created/list-all';
const _comments = '/x/v2/reply/wbi/main';

const _writes = {_follow, _webFollow, _batch, _unfavAll, _commentLike};

/// Lists every request; the iPhone app's writes are answered by [phone] and the website's by [web].
final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  HTTPResponse Function(HTTPRequest request) phone = done;
  HTTPResponse Function(HTTPRequest request) web = done;

  /// Folders 11 and 12; [kept] are the ones that hold the video.
  Set<int> kept = {};

  static HTTPResponse answer(
    HTTPRequest request, {
    int status = 200,
    Map<String, String> headers = const {},
    List<int> body = const [],
  }) => HTTPResponse(status: status, headers: headers, body: Uint8List.fromList(body), finalURL: request.url);

  static HTTPResponse json(HTTPRequest request, Object? data, {int code = 0, String message = '0'}) =>
      answer(request, body: utf8.encode(jsonEncode({'code': code, 'message': message, 'data': data})));

  static bool isGrpc(HTTPRequest request) => request.url.host == 'grpc.biliapi.net';

  static bool isPhone(HTTPRequest request) =>
      isGrpc(request) || !Uri.splitQueryString(utf8.decode(request.body!)).containsKey('csrf');

  static HTTPResponse done(HTTPRequest request) => isGrpc(request)
      ? answer(request, headers: const {'grpc-status': '0'}, body: GrpcFrame.encode(const []))
      : json(request, null);

  static HTTPResponse refused(HTTPRequest request) => isGrpc(request)
      ? answer(request, headers: const {'grpc-status': '2', 'grpc-message': '65004'})
      : json(request, null, code: 65004, message: '手机的话');

  static HTTPResponse riskControl(HTTPRequest request) => answer(request, status: 412);

  static HTTPResponse silent(HTTPRequest request) => throw TimeoutException('made up');

  List<String> get writes => [
    for (final request in asked)
      if (_writes.contains(request.url.path)) '${isPhone(request) ? 'phone' : 'web'} ${request.url.path}',
  ];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    final path = request.url.path;
    if (_writes.contains(path)) return isPhone(request) ? phone(request) : web(request);
    return switch (path) {
      _folders => json(request, {
        'list': [
          for (final id in [11, 12]) {'id': id, 'title': '$id', 'fav_state': kept.contains(id) ? 1 : 0},
        ],
      }),
      _comments => json(request, {
        'cursor': {'is_end': true, 'all_count': 1},
        'replies': [
          {
            'rpid': 5005,
            'oid': _aid,
            'mid': 2001,
            'like': 10,
            'member': {'mid': '2001', 'uname': '测试'},
            'content': {'message': '评论'},
          },
        ],
      }),
      '/x/web-interface/nav' => json(request, {
        'wbi_img': {
          'img_url': 'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png',
          'sub_url': 'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png',
        },
      }),
      _ => answer(request, status: 404),
    };
  }
}

const _pages = [
  VideoPage(cid: 777, page: 1, part: '', duration: 100),
  VideoPage(cid: 778, page: 2, part: '', duration: 100),
];

final _detail = VideoDetail(
  bvid: _bv,
  aid: _aid,
  title: '演示',
  cover: '',
  pubdate: 0,
  duration: 200,
  desc: '',
  descParts: const [],
  copyright: 1,
  owner: const VideoOwner(mid: 42, name: '演示UP主', face: ''),
  stat: const VideoStat(view: 1, danmaku: 1, reply: 1, favorite: 1, coin: 1, share: 1, like: 1),
  pages: _pages,
  season: null,
  staff: const [],
  width: 1920,
  height: 1080,
  honor: null,
  redirectURL: null,
);

/// A video page's actions and comments on a real client, as the page has them.
final class _Page {
  _Page({this.source = _source, bool phone = true}) {
    final logger = Logger(session: 'test');
    final client = BiliClient(
      transport: http,
      cookies: CookieJar({'SESSDATA': 's', 'bili_jct': 'j', 'DedeUserID': '7', 'buvid3': 'b', 'buvid4': 'b'}),
      logger: logger,
    );
    asPhone(client);
    if (!phone) {
      client.appToken = AppToken(
        accessToken: 'MADE-UP-ACCESS',
        refreshToken: 'MADE-UP-REFRESH',
        mid: 7,
        expiresAt: DateTime.utc(2099),
        identity: OfficialIdentity.android,
      );
    }
    details = VideoPageDetailsModel(
      session: session,
      api: ClientPageApi(client),
      isLoggedIn: () => true,
      accountMid: () => 7,
      requestLogin: () {},
      toast: toasts.add,
      playSource: () => source ?? PlaySource.unknown,
      periodic: (_, _) => Timer(Duration.zero, () {})..cancel(),
      logger: logger,
    );
    comments = CommentsModel(
      aid: _aid,
      upMid: 42,
      api: ClientPageApi(client),
      drafts: CommentDrafts(),
      isLoggedIn: () => true,
      accountMid: () => 7,
      requestLogin: () {},
      toast: toasts.add,
      playSource: () => source,
      logger: logger,
    );
    show(777);
  }

  final http = _Http();
  final session = FakePlayerSession();
  final toasts = <String>[];
  PlaySource? source;
  late final VideoPageDetailsModel details;
  late final CommentsModel comments;

  VideoActions get actions => details.actions!;
  Comment get comment => comments.comments.single;

  void show(int cid) {
    session
      ..detail = _detail
      ..video = const VideoView(bvid: _bv, aid: _aid, pages: _pages)
      ..part = _pages.firstWhere((page) => page.cid == cid)
      ..changed();
  }

  /// The 收藏 sheet with [folders] tapped, closed by 完成.
  Future<void> favourite(List<int> folders) async {
    final sheet = actions.openFolders();
    await pumpEventQueue();
    folders.forEach(sheet.toggle);
    await sheet.commit();
    sheet.dispose();
  }

  Future<void> likeComment() async {
    await comments.ensureLoaded();
    await comments.toggleLike(comment);
  }

  void dispose() {
    comments.dispose();
    details.dispose();
    session.dispose();
  }
}

typedef _Tap = ({
  String name,
  String phone,
  String web,
  Future<void> Function(_Page page) press,
  bool Function(_Page page) shown,
});

final _taps = <_Tap>[
  (
    name: '关注',
    phone: _follow,
    web: _webFollow,
    press: (page) => page.actions.toggleFollow(),
    shown: (page) => page.actions.following,
  ),
  (
    name: '收藏',
    phone: _batch,
    web: _batch,
    press: (page) => page.favourite([11]),
    shown: (page) => page.actions.favorited,
  ),
  (
    name: "a comment's 点赞",
    phone: _commentLike,
    web: _commentLike,
    press: (page) => page.likeComment(),
    shown: (page) => page.comment.action == 1 && page.comment.likes == 11,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Page page;
  void open({PlaySource? source = _source, bool phone = true}) {
    page = _Page(source: source, phone: phone);
    addTearDown(page.dispose);
  }

  for (final tap in _taps) {
    group(tap.name, () {
      test('done by the iPhone app\'s call stays', () async {
        open();
        await tap.press(page);
        expect(page.http.writes, ['phone ${tap.phone}']);
        expect(tap.shown(page), isTrue);
        expect(page.toasts, isEmpty);
      });

      test('refused there, the website does it', () async {
        open();
        page.http.phone = _Http.refused;
        await tap.press(page);
        expect(page.http.writes, ['phone ${tap.phone}', 'web ${tap.web}']);
        expect(tap.shown(page), isTrue);
        expect(page.toasts, isEmpty);
      });

      test('refused by both, it goes back with the website\'s words', () async {
        open();
        page.http
          ..phone = _Http.refused
          ..web = (request) => _Http.json(request, null, code: 65004, message: '网页的话');
        await tap.press(page);
        expect(page.http.writes, ['phone ${tap.phone}', 'web ${tap.web}']);
        expect(tap.shown(page), isFalse);
        expect(page.toasts, ['网页的话']);
      });

      for (final (name, answer) in [
        ('without an answer', _Http.silent),
        ('turned down by risk control', _Http.riskControl),
      ]) {
        test('$name, it goes back and nothing follows', () async {
          open();
          page.http.phone = answer;
          await tap.press(page);
          expect(page.http.writes, ['phone ${tap.phone}']);
          expect(tap.shown(page), isFalse);
          expect(page.toasts, hasLength(1));
        });
      }

      test('the website\'s on an Android token and in 竖屏', () async {
        open(phone: false);
        await tap.press(page);
        expect(page.http.writes, ['web ${tap.web}']);
        expect(tap.shown(page), isTrue);

        open(source: _vertical);
        await tap.press(page);
        expect(page.http.writes, ['web ${tap.web}']);
        expect(tap.shown(page), isTrue);
      });
    });
  }

  test('关注 names the part playing and one id a page, and the play it is tapped in', () async {
    open();
    await page.actions.toggleFollow();
    page
      ..show(778)
      ..source = PlaySource.related;
    await page.actions.toggleFollow();
    final [first, second] = [
      for (final request in page.http.asked)
        if (request.url.path == _follow) ProtobufMessage(GrpcFrame.decode(request.body!)),
    ];
    expect((first.integer(1), first.integer(2), second.integer(2)), (42, 1, 2));
    expect((jsonDecode(first.text(5)) as Map)['entity_id'], '777');
    expect((jsonDecode(second.text(5)) as Map)['entity_id'], '778');
    expect((first.text(6), second.text(6)), (_source.fromSpmid, PlaySource.related.fromSpmid));
    expect(first.text(8), hasLength(8));
    expect(second.text(8), first.text(8));
    final once = first.text(8);

    open();
    await page.actions.toggleFollow();
    final other = page.http.asked.lastWhere((request) => request.url.path == _follow);
    expect(ProtobufMessage(GrpcFrame.decode(other.body!)).text(8), isNot(once));
  });

  group('收藏 taken off', () {
    for (final (name, kept, tapped, write) in [
      ('the last folder: out of everything', {11}, [11], 'phone $_unfavAll'),
      ('every folder at once: out of everything', {11, 12}, [11, 12], 'phone $_unfavAll'),
      ('one folder of two: the website\'s', {11, 12}, [11], 'web $_batch'),
      ('one folder for another: the website\'s', {11}, [11, 12], 'web $_batch'),
    ]) {
      test(name, () async {
        open();
        page.http.kept = kept;
        await page.favourite(tapped);
        expect(page.http.writes, [write]);
      });
    }

    test('without the folders\' word that none keeps it, the website\'s', () async {
      open();
      await page.actions.applyFavourites(add: [], remove: [11]);
      expect(page.http.writes, ['web $_batch']);
    });
  });

  test('a comment\'s 点赞 and its taking back name one list; a list on no play is the website\'s', () async {
    open();
    await page.likeComment();
    await page.comments.toggleLike(page.comment);
    final forms = [
      for (final request in page.http.asked)
        if (request.url.path == _commentLike) Uri.splitQueryString(utf8.decode(request.body!)),
    ];
    expect([for (final form in forms) form['action']], ['1', '0']);
    expect(forms.first['container_uuid'], hasLength(36));
    expect(forms.last['container_uuid'], forms.first['container_uuid']);

    page.source = null;
    await page.comments.toggleLike(page.comment);
    expect(page.http.writes.last, 'web $_commentLike');
  });
}
