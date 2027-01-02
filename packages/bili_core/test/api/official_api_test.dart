import 'package:bili_core/api.dart';
import 'package:test/test.dart';

import 'app_signer_test.dart' show fields, makeClient, signedBy;
import 'fake_http.dart';
import 'official_identity_test.dart' show iphoneParams;
import 'space_api_test.dart' show androidParams;

const likePath = '/x/v2/view/like';
final token = AppToken(accessToken: 'ACCESS', refreshToken: 'REFRESH', mid: 7, expiresAt: DateTime.utc(2027, 4, 1));

/// What signing adds to a call, and `action_id`, which is random.
const _signing = {'access_key', 'appkey', 'ts', 'sign', 'action_id'};

void main() {
  group('AppToken', () {
    test('keeps its fields through JSON and prints neither token', () {
      expect(AppToken.fromJson(token.toJson()), token);
      expect('$token', isNot(contains('ACCESS')));
      expect('$token', isNot(contains('REFRESH')));
    });

    test("one stored before identities existed is the Android app's; an iPhone token stays one through JSON", () {
      expect(AppToken.fromJson(token.toJson()..remove('identity')), token);
      expect(token.identity, OfficialIdentity.android);
      final iphone = AppToken.fromJson({...token.toJson(), 'identity': 'iphone'});
      expect(iphone.identity, OfficialIdentity.iphone);
      expect(AppToken.fromJson(iphone.toJson()), iphone);
      expect(iphone, isNot(token));
    });

    test('an issued token counts expires_in from now', () {
      final issued = AppToken.issued({
        'access_token': 'A',
        'refresh_token': 'R',
        'mid': 7,
        'expires_in': 86400,
      }, now: DateTime.utc(2026, 10, 22));
      expect(issued.expiresAt, DateTime.utc(2026, 10, 23));
    });

    test('renewal is due only within its last 30 days', () {
      expect(token.dueForRenewal(DateTime.utc(2027, 3, 1)), isFalse);
      expect(token.dueForRenewal(DateTime.utc(2027, 3, 3)), isTrue);
      expect(token.expired(DateTime.utc(2027, 3, 31)), isFalse);
      expect(token.expired(DateTime.utc(2027, 4, 1)), isTrue);
    });

    test('an empty token does not decode', () {
      expect(
        () => AppToken.fromJson({'access_token': '', 'refresh_token': 'R', 'mid': 7, 'expires_at': 1}),
        throwsA(isA<DecodeError>()),
      );
    });
  });

  group('official account calls', () {
    test('without a token nothing is sent', () async {
      final http = FakeHTTP();
      await expectLater(
        makeClient(http).officialLike(aid: 1, on: true, source: PlaySource.unknown),
        throwsA(BiliError.noAppToken),
      );
      expect(http.requestsTo(likePath), isEmpty);
    });

    test('carry the token and the signature, never the cookies or csrf', () async {
      final http = FakeHTTP();
      http.routes[likePath] = (200, '{"code":0,"message":"0","ttl":1,"data":{"toast":"点赞收到！"}}');
      final client = makeClient(http)
        ..appToken = token
        ..appBuvid = 'XYDEVICE';
      await client.officialLike(aid: 1, on: true, source: PlaySource.unknown);
      final request = http.requestsTo(likePath).single;
      expect(request.url.toString(), 'https://app.bilibili.com$likePath');
      final form = fields(request, http);
      expect(form['access_key'], 'ACCESS');
      expect(form['aid'], '1');
      expect(form['like'], '0');
      expect(form['sign'], isNotNull);
      expect(form.containsKey('csrf'), isFalse);
      expect(request.headers['Cookie'], isNull);
      expect(request.headers['buvid'], 'XYDEVICE');
    });

    test('a rejected token is reported, then the call throws', () async {
      final http = FakeHTTP();
      http.routes[likePath] = (200, '{"code":-101,"message":"账号未登录","ttl":1}');
      final rejected = <String>[];
      final client = makeClient(http)
        ..appToken = token
        ..onAppTokenRejected = rejected.add;
      await expectLater(
        client.officialLike(aid: 1, on: true, source: PlaySource.unknown),
        throwsA(const BiliError.api(code: -101, message: '账号未登录')),
      );
      expect(rejected, ['ACCESS']);
    });

    test('点赞, 投币 and 不喜欢 send PiliPlus\'s fields, where 0 means on for 点赞 and 不喜欢', () async {
      final http = FakeHTTP();
      const coinPath = '/x/v2/view/coin/add';
      const dislikePath = '/x/v2/view/dislike';
      for (final path in [likePath, coinPath, dislikePath]) {
        http.routes[path] = (200, '{"code":0,"message":"0","ttl":1}');
      }
      final client = makeClient(http)..appToken = token;
      await client.officialLike(aid: 3, on: false, source: PlaySource.unknown);
      await client.officialCoin(aid: 3, multiply: 2, alsoLike: true, source: PlaySource.unknown);
      await client.officialCoin(aid: 3, multiply: 1, alsoLike: false, source: PlaySource.unknown);
      await client.officialDislike(aid: 3, on: true);
      await client.officialDislike(aid: 3, on: false);

      Map<String, String> sent(String path, int index) {
        final form = fields(http.requestsTo(path)[index], http);
        expect(form['access_key'], 'ACCESS', reason: path);
        expect(form['aid'], '3', reason: path);
        return form;
      }

      expect(sent(likePath, 0)['like'], '1');
      expect(sent(coinPath, 0), allOf(containsPair('multiply', '2'), containsPair('select_like', '1')));
      expect(sent(coinPath, 1), allOf(containsPair('multiply', '1'), containsPair('select_like', '0')));
      expect(sent(dislikePath, 0)['dislike'], '0');
      expect(sent(dislikePath, 1)['dislike'], '1');
      for (final path in [coinPath, dislikePath]) {
        expect(http.requestsTo(path).first.url.toString(), 'https://app.bilibili.com$path');
      }
    });

    group('under the iPhone identity', () {
      const coinPath = '/x/v2/view/coin/add';
      late FakeHTTP http;
      late BiliClient client;

      const card = FeedCard(
        aid: 3,
        bvid: 'BV1test00003',
        cid: 30,
        title: '',
        cover: '',
        duration: 1,
        views: 0,
        danmaku: 0,
        ownerName: '',
        ownerMid: 42,
        reason: null,
        isVertical: false,
        trackId: 'track-0003',
        flowData: '{"flow_card_type":"made-up"}',
      );

      setUp(() {
        http = FakeHTTP();
        for (final path in [likePath, coinPath]) {
          http.routes[path] = (200, '{"code":0,"message":"0","ttl":1}');
        }
        client = makeClient(http)..appToken = AppToken.fromJson({...token.toJson(), 'identity': 'iphone'});
      });

      /// The last call to [path], less what every iPhone call carries and its `action_id`, which is checked here.
      Map<String, String> sent(String path) {
        final form = fields(http.requestsTo(path).last, http);
        expect(form['action_id'], matches(RegExp(r'^[0-9A-F]{8}$')));
        return form..removeWhere((key, _) => iphoneParams.containsKey(key) || _signing.contains(key));
      }

      const unknownPlay = {
        'from': '',
        'from_spmid': '',
        'spmid': 'united.player-video-detail.0.0',
        'track_id': '',
        'source': 'view_vvoucher',
        'goto': '',
      };
      final recommendPlay = {...unknownPlay, 'from': '7', 'from_spmid': 'tm.recommend.0.0', 'track_id': 'track-0003'};

      test('点赞 names the play it was given in, without its flow data', () async {
        const own = {'aid': '3', 'channel': 'pink_overseas', 'ogv_type': '0', 'token': ''};
        await client.officialLike(aid: 3, on: true, source: PlaySource.recommend(card));
        expect(sent(likePath), {...own, 'like': '0', ...recommendPlay});
        await client.officialLike(aid: 3, on: false, source: PlaySource.unknown);
        expect(sent(likePath), {...own, 'like': '1', ...unknownPlay});
      });

      test('投币 names the play it was given in, without its flow data', () async {
        const own = {'aid': '3', 'avtype': '1', 'teenagers_age': '16'};
        await client.officialCoin(aid: 3, multiply: 2, alsoLike: true, source: PlaySource.recommend(card));
        expect(sent(coinPath), {...own, 'multiply': '2', 'select_like': '1', ...recommendPlay});
        await client.officialCoin(aid: 3, multiply: 1, alsoLike: false, source: PlaySource.unknown);
        expect(sent(coinPath), {...own, 'multiply': '1', 'select_like': '0', ...unknownPlay});
      });

      test('every call has an action_id of its own', () async {
        for (var i = 0; i < 4; i++) {
          await client.officialLike(aid: 3, on: true, source: PlaySource.unknown);
          await client.officialCoin(aid: 3, multiply: 1, alsoLike: false, source: PlaySource.unknown);
        }
        expect({for (final request in http.requests) fields(request, http)['action_id']}, hasLength(8));
      });

      test('the signature covers the new fields', () async {
        await client.officialLike(aid: 3, on: true, source: PlaySource.recommend(card));
        final form = formFields(http.bodyText(http.requestsTo(likePath).single));
        expect(form['sign'], signedBy(AppSigner.iphone, form));
      });
    });

    test("the Android identity's 点赞 and 投币 name no play", () async {
      final http = FakeHTTP();
      const coinPath = '/x/v2/view/coin/add';
      for (final path in [likePath, coinPath]) {
        http.routes[path] = (200, '{"code":0,"message":"0","ttl":1}');
      }
      final client = makeClient(http)..appToken = token;
      await client.officialLike(aid: 3, on: true, source: PlaySource.search);
      await client.officialCoin(aid: 3, multiply: 1, alsoLike: false, source: PlaySource.search);
      Map<String, String> own(String path) =>
          fields(http.requestsTo(path).single, http)
            ..removeWhere((key, _) => androidParams.containsKey(key) || _signing.contains(key));
      expect(own(likePath), {'aid': '3', 'like': '0'});
      expect(own(coinPath), {'aid': '3', 'multiply': '1', 'select_like': '0'});
    });

    test('any other refusal leaves the token alone', () async {
      final http = FakeHTTP();
      http.routes[likePath] = (200, '{"code":65006,"message":"已赞过","ttl":1}');
      final rejected = <String>[];
      final client = makeClient(http)
        ..appToken = token
        ..onAppTokenRejected = rejected.add;
      await expectLater(
        client.officialLike(aid: 1, on: true, source: PlaySource.unknown),
        throwsA(isA<BiliAPIError>()),
      );
      expect(rejected, isEmpty);
    });
  });
}
