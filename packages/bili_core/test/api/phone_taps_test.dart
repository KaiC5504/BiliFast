import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/api/grpc_refusal.dart';
import 'package:bili_core/src/shared/protobuf_message.dart';
import 'package:bili_core/src/shared/protobuf_writer.dart';
import 'package:test/test.dart';

import 'ticket_call_test.dart' show buvid, fingerprintId;

const _relation = '/bilibili.relation.interface.v1.RelationInterface/ModifyRelation';
const _webRelation = '/x/relation/modify';
const _batch = '/x/v3/fav/resource/batch-deal';
const _unfavAll = '/x/v3/fav/resource/unfav-all';
const _commentLike = '/x/v2/reply/action';

const _aid = 900000001;
const _mid = 42;
const _cid = 777;
const _rpid = 5005;
const _page = '0A1B2C3D';
const _list = '00000000-1111-4222-8333-444444444444';
const _source = PlaySource(fromSpmid: 'tm.recommend.0.0', from: '7', trackId: 'TRACK-SENT');
final _vertical = PlaySource.story(entry: _source, entered: true, trackId: 'TRACK-SENT');

/// Lists every request. The iPhone app's calls are answered by [phone], the website's with a plain success.
final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  FutureOr<HTTPResponse> Function(HTTPRequest request)? phone;

  static HTTPResponse answer(
    HTTPRequest request, {
    int status = 200,
    Map<String, String> headers = const {},
    List<int> body = const [],
  }) => HTTPResponse(status: status, headers: headers, body: Uint8List.fromList(body), finalURL: request.url);

  static HTTPResponse code(HTTPRequest request, int code, [String message = '0']) =>
      answer(request, body: utf8.encode('{"code":$code,"message":"$message"}'));

  static HTTPResponse done(HTTPRequest request) => isGrpc(request)
      ? answer(request, headers: const {'grpc-status': '0'}, body: GrpcFrame.encode(const []))
      : code(request, 0);

  static bool isGrpc(HTTPRequest request) => request.url.host == 'grpc.biliapi.net';

  /// The website's writes carry the login's csrf, the app's its token.
  static bool isPhone(HTTPRequest request) => isGrpc(request) || !form(request).containsKey('csrf');

  static Map<String, String> form(HTTPRequest request) => Uri.splitQueryString(utf8.decode(request.body!));

  List<String> get paths => [for (final request in asked) '${isPhone(request) ? 'phone' : 'web'} ${request.url.path}'];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    return isPhone(request) ? await (phone ?? done)(request) : code(request, 0);
  }
}

typedef _Tap = ({
  String name,
  String phone,
  String web,
  Future<void> Function(BiliClient client, PlaySource? source) send,
});

final _taps = <_Tap>[
  (
    name: '关注',
    phone: _relation,
    web: _webRelation,
    send: (client, source) => client.follow(mid: _mid, on: true, source: source, cid: _cid, pageId: _page),
  ),
  (
    name: '收藏',
    phone: _batch,
    web: _batch,
    send: (client, source) => client.updateFavourites(aid: _aid, add: [11, 12], remove: [], source: source),
  ),
  (
    name: '收藏 taken off',
    phone: _unfavAll,
    web: _batch,
    send: (client, source) =>
        client.updateFavourites(aid: _aid, add: [], remove: [11], inNoFolder: true, source: source),
  ),
  (
    name: "a comment's 点赞",
    phone: _commentLike,
    web: _commentLike,
    send: (client, source) => client.likeComment(aid: _aid, rpid: _rpid, on: true, source: source, listId: _list),
  ),
];

void main() {
  late _Http http;
  late MemorySink sink;
  late BiliClient client;

  AppToken token(OfficialIdentity identity) => AppToken(
    accessToken: 'MADE-UP-ACCESS',
    refreshToken: 'MADE-UP-REFRESH',
    mid: 7,
    expiresAt: DateTime.utc(2099),
    identity: identity,
  );

  setUp(() {
    http = _Http();
    sink = MemorySink();
    client =
        BiliClient(
            transport: http,
            cookies: CookieJar({'SESSDATA': 's', 'bili_jct': 'CSRF', 'DedeUserID': '7', 'buvid3': 'b3'}),
            logger: Logger(session: 'test')..add(sink),
          )
          ..appBuvid = buvid
          ..appToken = token(OfficialIdentity.iphone);
    client.ticketStore = TicketStore(
      client,
      fingerprintId: fingerprintId,
      saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
    );
  });

  ProtobufMessage relationSent(HTTPRequest request) => ProtobufMessage(GrpcFrame.decode(request.body!));

  /// A form without the fields every signed call carries.
  Map<String, String> own(HTTPRequest request) => {
    for (final MapEntry(:key, :value) in _Http.form(request).entries)
      if (!const {
        'access_key',
        'actionKey',
        'appkey',
        'build',
        'c_locale',
        'device',
        'disable_rcmd',
        'mobi_app',
        'platform',
        's_locale',
        'sign',
        'ts',
      }.contains(key))
        key: value,
  };

  final hex = matches(RegExp(r'^[0-9A-F]{8}$'));

  for (final tap in _taps) {
    group(tap.name, () {
      test('goes out once, as the iPhone app\'s call, and no id or token reaches the log', () async {
        await tap.send(client, _source);
        expect(http.paths, ['phone ${tap.phone}']);
        final logged = [for (final event in sink.events) jsonEncode(event.toJson())].join('\n');
        expect(logged, contains('phone call ok'));
        for (final secret in ['$_aid', '"$_mid"', '$_cid', '$_rpid', _page, _list, 'TRACK', 'MADE-UP', 'entity']) {
          expect(logged, isNot(contains(secret)));
        }
      });

      for (final headers in const [
        {'grpc-status': '22009'},
        {'grpc-status': '2', 'grpc-message': '22009'},
        {'grpc-status': '12'},
      ]) {
        test('refused ($headers), the website is asked', () async {
          http.phone = (request) =>
              _Http.isGrpc(request) ? _Http.answer(request, headers: headers) : _Http.code(request, 22009, '已达上限');
          await tap.send(client, _source);
          expect(http.paths, ['phone ${tap.phone}', 'web ${tap.web}']);
        });
      }

      test('an HTTP refusal: the website is asked', () async {
        http.phone = (request) => _Http.answer(request, status: 404);
        await tap.send(client, _source);
        expect(http.paths, ['phone ${tap.phone}', 'web ${tap.web}']);
      });

      for (final (name, error) in <(String, Exception)>[
        ('timed out', TimeoutException('made up')),
        ('a lost connection', const SocketException('made up')),
      ]) {
        test('$name: it may have been done, so nothing else is asked', () async {
          http.phone = (_) => throw error;
          await expectLater(tap.send(client, _source), throwsA(isA<BiliNetworkError>()));
          expect(http.paths, ['phone ${tap.phone}']);
        });
      }

      for (final (name, status, code, body) in <(String, int, int, String?)>[
        ('a gateway timeout', 504, 14, null),
        ('a service timeout', 200, 4, '{"code":-504,"message":"made up"}'),
        ('a server\'s error', 200, 13, '{"code":-500,"message":"made up"}'),
        ('an answer that can\'t be read', 200, 0, '{"code":'),
      ]) {
        test('$name: it may have been done, so nothing else is asked, and the next tap is the website\'s', () async {
          http.phone = (request) => _Http.isGrpc(request)
              ? _Http.answer(
                  request,
                  headers: {if (code != 0) 'grpc-status': '$code'},
                  body: code == 0 ? [1, 2] : const [],
                )
              : _Http.answer(request, status: status, body: utf8.encode(body ?? ''));
          await expectLater(tap.send(client, _source), throwsA(anything));
          expect(http.paths, ['phone ${tap.phone}']);
          http.asked.clear();
          await tap.send(client, _source);
          expect(http.paths, ['web ${tap.web}']);
        });
      }

      for (final (name, error, next) in <(String, Exception, String)>[
        ('timed out', TimeoutException('made up'), 'web ${tap.web}'),
        ('a phone\'s own timeout', const BiliError.network('NSError', code: -1001), 'web ${tap.web}'),
        ('a lost connection', const SocketException('made up'), 'phone ${tap.phone}'),
      ]) {
        test('$name: the next tap goes to ${next.split(' ').first}', () async {
          http.phone = (_) => throw error;
          await expectLater(tap.send(client, _source), throwsA(isA<BiliNetworkError>()));
          http
            ..asked.clear()
            ..phone = null;
          await tap.send(client, _source);
          expect(http.paths, [next]);
        });
      }

      for (final (name, answer) in <(String, HTTPResponse Function(HTTPRequest request))>[
        ('412', (request) => _Http.answer(request, status: 412)),
        (
          '-352',
          (request) => _Http.isGrpc(request)
              ? _Http.answer(request, headers: const {'grpc-status': '-352'})
              : _Http.code(request, -352),
        ),
      ]) {
        test('risk control\'s $name is followed by nothing, and ends the iPhone app\'s calls', () async {
          http.phone = answer;
          await expectLater(tap.send(client, _source), throwsA(isA<BiliRiskControlError>()));
          expect(http.paths, ['phone ${tap.phone}']);
          http.asked.clear();
          await tap.send(client, _source);
          expect(http.paths, ['web ${tap.web}'], reason: 'the next tap');
        });
      }

      for (final (name, change, source) in <(String, void Function(BiliClient client), PlaySource?)>[
        ('an Android token', (client) => client.appToken = token(OfficialIdentity.android), _source),
        ('no token', (client) => client.appToken = null, _source),
        ('no device id', (client) => client.appBuvid = null, _source),
        ('another account\'s token', (client) => client.cookies.set('DedeUserID', '8'), _source),
        ('no play named', (_) {}, null),
        ('竖屏', (_) {}, _vertical),
      ]) {
        test('$name: the website alone', () async {
          change(client);
          await tap.send(client, source);
          expect(http.paths, ['web ${tap.web}']);
        });
      }
    });
  }

  test('Bilibili\'s own code is read from a refusal\'s message or its details', () {
    String details(int code) => base64.encode(
      ProtobufWriter.of({
        1: 2,
        3: ProtobufWriter.of({
          1: 'made.up/Status',
          2: ProtobufWriter.of({1: code}).data,
        }).data,
      }).data,
    );
    for (final (headers, code) in [
      ({'grpc-status-details-bin': details(22009)}, 22009),
      ({'grpc-status-details-bin': details(-504)}, -504),
      (const {'grpc-message': '22009'}, 22009),
      (const {'grpc-message': '-504'}, -504),
      (const {'grpc-message': 'made up 22009'}, null),
      (const {'grpc-status-details-bin': 'not base64!'}, null),
      (const <String, String>{}, null),
    ]) {
      expect(GrpcRefusal.code(headers), code, reason: '$headers');
    }
  });

  test('关注 names the person, the page, the part and the play', () async {
    await client.follow(mid: _mid, on: true, source: _source, cid: _cid, pageId: _page);
    await client.follow(mid: _mid, on: false, source: PlaySource.unknown, cid: _cid, pageId: _page);
    final [on, off] = [for (final request in http.asked) relationSent(request)];
    expect((on.integer(1), on.integer(2), on.integer(3)), (_mid, 1, 22));
    expect(on.text(4), PlaySource.videoPage);
    expect(on.text(5), '{"entity":"video","entity_id":"$_cid"}');
    expect((on.text(6), on.text(7), on.text(8)), ('tm.recommend.0.0', 'TRACK-SENT', _page));
    expect((off.integer(2), off.text(6), off.text(7), off.text(8)), (2, '', '', _page));
  });

  for (final (name, headers, body) in <(String, Map<String, String>, List<int>)>[
    ('an empty message, its trailer dropped', const {}, GrpcFrame.encode(const [])),
    ('an empty message, not compressed', const {'grpc-status': '0'}, [0, 0, 0, 0, 0]),
    ('a good status and no message', const {'grpc-status': '0'}, const []),
  ]) {
    test('关注 answered with $name was done', () async {
      http.phone = (request) => _Http.answer(request, headers: headers, body: body);
      for (var i = 0; i < 4; i++) {
        await client.follow(mid: _mid, on: true, source: _source, cid: _cid, pageId: _page);
      }
      expect(http.paths, List.filled(4, 'phone $_relation'), reason: 'none counts as a failure');
    });
  }

  for (final headers in const [
    <String, String>{},
    {'grpc-status': '1'},
    {'grpc-status': '2'},
    {'grpc-status': '10'},
    {'grpc-status': '15'},
    {'grpc-status': '-500'},
    {'grpc-status': '-504'},
    {'grpc-status': '-599'},
    {'grpc-status': '2', 'grpc-message': '-504'},
  ]) {
    test('关注 answered with nothing but $headers may have been done', () async {
      http.phone = (request) => _Http.answer(request, headers: headers);
      await expectLater(_taps.first.send(client, _source), throwsA(anything));
      expect(http.paths, ['phone $_relation']);
    });
  }

  test('关注 that doesn\'t know the part or its page is the website\'s', () async {
    await client.follow(mid: _mid, on: true, source: _source, pageId: _page);
    await client.follow(mid: _mid, on: true, source: _source, cid: _cid);
    expect(http.paths, ['web $_webRelation', 'web $_webRelation']);
  });

  test('收藏 names the chosen folders and the play, on the API\'s host', () async {
    await client.updateFavourites(aid: _aid, add: [11, 12], remove: [], source: _source);
    final request = http.asked.single;
    expect(request.url.host, 'api.bilibili.com');
    expect(own(request), {
      'resources': '$_aid:2',
      'add_media_ids': '11,12',
      'action_id': hex,
      'extra': '{"spmid":"${PlaySource.videoPage}","from_spmid":"tm.recommend.0.0"}',
      'teenagers_age': '16',
      'statistics': isNotEmpty,
    });
  });

  test('收藏 taken off everywhere names the video and the play', () async {
    await client.updateFavourites(aid: _aid, add: [], remove: [11], inNoFolder: true, source: _source);
    final request = http.asked.single;
    expect(request.url.host, 'api.bilibili.com');
    expect(own(request), {
      'rid': '$_aid',
      'type': '2',
      'action_id': hex,
      'spmid': PlaySource.videoPage,
      'from_spmid': 'tm.recommend.0.0',
      'teenagers_age': '16',
      'statistics': isNotEmpty,
    });
  });

  test('收藏 taken out of some folders, or moved, is one call of the website\'s', () async {
    await client.updateFavourites(aid: _aid, add: [], remove: [11], source: _source);
    await client.updateFavourites(aid: _aid, add: [12], remove: [11], source: _source);
    await client.updateFavourites(aid: _aid, add: [12], remove: [11], inNoFolder: true, source: _source);
    expect(http.paths, List.filled(3, 'web $_batch'));
    expect(_Http.form(http.asked.first)['del_media_ids'], '11');
  });

  test('a comment\'s 点赞 names its list and the play, and its taking back says 0', () async {
    await client.likeComment(aid: _aid, rpid: _rpid, on: true, source: _source, listId: _list);
    await client.likeComment(aid: _aid, rpid: _rpid, on: false, source: _source, listId: _list);
    final request = http.asked.first;
    expect(request.url.host, 'api.bilibili.com');
    expect(request.headers['Accept'], 'application/json');
    expect(request.headers['User-Agent'], endsWith('request_type/ktor'));
    expect(own(request), {
      'oid': '$_aid',
      'type': '1',
      'rpid': '$_rpid',
      'action': '1',
      'scene': 'detail',
      'spmid': PlaySource.videoPage,
      'from_spmid': 'tm.recommend.0.0',
      'track_id': 'TRACK-SENT',
      'channel': IphoneLabels.channel,
      'container_uuid': _list,
      'scm_action_id': hex,
      'statistics': '{"appId":1,"platform":1,"version":"${IphoneLabels.version}"}',
    });
    expect(own(http.asked.last)['action'], '0');
    expect(own(http.asked.last)['scm_action_id'], isNot(own(request)['scm_action_id']));
  });

  test('a post\'s comments, and a list that names none of its own, keep the website\'s 点赞', () async {
    await client.likeComment(aid: _aid, rpid: _rpid, on: true, type: 11, source: _source, listId: _list);
    await client.likeComment(aid: _aid, rpid: _rpid, on: true, source: _source);
    expect(http.paths, ['web $_commentLike', 'web $_commentLike']);
  });

  test('the ids a page and a list are given have the app\'s form and are new each time', () {
    expect(BiliClientPhoneActions.newPageId(), hex);
    final list = BiliClientPhoneActions.newCommentListId();
    expect(list, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(BiliClientPhoneActions.newCommentListId(), isNot(list));
  });
}
