import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/src/api/phone_call.dart';
import 'package:bili_core/src/api/phone_video_page.dart';
import 'package:bili_core/src/api/phone_view.dart';
import 'package:bili_core/src/danmaku/protobuf_reader.dart';
import 'package:test/test.dart';

import 'fake_http.dart';
import 'phone_view_answer.dart';

typedef _A = PhoneViewAnswer;

PhoneVideoPage _read(Uint8List answer, {int aid = _A.aid}) => PhoneView.read(answer, aid: aid);

Matcher _left(String why) => throwsA(isA<LeftToWebsite>().having((left) => left.why, 'why', why));

/// What the website's view says of the same made-up video.
const _webView = r'''
{"code":0,"data":{"bvid":"BV1GJ411x7h7","aid":80433022,"copyright":1,"pic":"https://i0.hdslb.com/bfs/archive/cover.jpg",
"title":"测试视频","pubdate":1760000000,"desc":"视频简介 @测试用户",
"desc_v2":[{"raw_text":"视频简介 ","type":1,"biz_id":0},{"raw_text":"测试用户","type":2,"biz_id":42}],"duration":312,
"owner":{"mid":4242,"name":"演示UP主","face":"https://i0.hdslb.com/bfs/face/made-up.jpg"},
"stat":{"view":123456,"danmaku":321,"reply":456,"favorite":7890,"coin":2345,"share":678,"like":9131},
"dimension":{"width":1920,"height":1080,"rotate":0},"staff":[],
"pages":[{"cid":137649199,"page":1,"part":"测试视频","duration":312}]}}''';

const _webRelation = '{"code":0,"data":{"attention":false,"favorite":true,"like":true,"dislike":false,"coin":2}}';

const _webCard = r'''
{"code":0,"data":{"card":{"mid":"4242","name":"演示UP主","face":"https://i0.hdslb.com/bfs/face/made-up.jpg",
"vip":{"status":1},"Official":{"type":0}},"following":false,"archive_count":410,"follower":475000}}''';

const _webTags = '{"code":0,"data":[{"tag_id":111,"tag_name":"测试标签","tag_type":"old_channel"}]}';

const _webRelated = r'''
{"code":0,"data":[{"aid":90000001,"bvid":"BVID","cid":137650001,"title":"相关视频一","duration":605,
"pic":"https://i0.hdslb.com/bfs/archive/90000001.jpg",
"owner":{"mid":77,"name":"另一个UP","face":"https://i0.hdslb.com/bfs/face/other.jpg"},
"stat":{"view":50000,"danmaku":0,"like":1500},"dimension":{"width":1920,"height":1080,"rotate":0}}]}''';

T _web<T>(String json, T Function(Object? json) decode) => decodeEnvelope(json, decode).data as T;

void main() {
  test('the request names the video, the play, the screen and the card, field by field', () {
    Map<int, List<Object>> fields(Uint8List data) {
      final reader = ProtobufReader(data);
      final read = <int, List<Object>>{};
      for (var tag = reader.next(); tag != null; tag = reader.next()) {
        (read[tag.field] ??= []).add(
          tag.wireType == 0 ? reader.varint() : String.fromCharCodes(reader.lengthDelimited()),
        );
      }
      return read;
    }

    Uint8List bytes(Object text) => Uint8List.fromList((text as String).codeUnits);
    final sent = fields(
      PhoneView.request(
        aid: _A.aid,
        quality: 80,
        source: PlaySource.relatedCard(_read(_A.page()).related.single),
        phone: PhoneFacts.recorded,
        sessionId: '0123456789abcdef0123456789abcdef',
      ),
    );
    expect(sent.keys, [1, 3, 4, 5, 6, 7, 8, 9, 14]);
    expect(sent[1], [_A.aid]);
    expect(sent[3], ['2']);
    expect(sent[4], ['united.player-video-detail.0.0']);
    expect(sent[5], ['united.player-video-detail.relatedvideo.0']);
    expect(sent[6], ['0123456789abcdef0123456789abcdef']);
    expect(sent[8], ['TRACK-0001']);
    expect(fields(bytes(sent[9]!.single)), {
      1: ['autoplay'],
      2: ['0'],
    });
    expect(sent[14], ['normal']);
    final player = fields(bytes(sent[7]!.single));
    expect(
      [player[1], player[3], player[5], player[7]],
      [
        [80],
        [17364],
        [1],
        [1],
      ],
    );
    expect(
      [for (final pair in player[8]!) fields(bytes(pair))],
      [
        {
          1: ['short_edge'],
          2: ['1320'],
        },
        {
          1: ['long_edge'],
          2: ['2868'],
        },
      ],
    );
  });

  test('a play from a place the app has no name for leaves its fields out', () {
    final request = PhoneView.request(
      aid: 1,
      quality: 80,
      source: PlaySource.unknown,
      phone: PhoneFacts.recorded,
      sessionId: 'x',
    );
    final reader = ProtobufReader(request);
    final numbers = <int>[];
    for (var tag = reader.next(); tag != null; tag = reader.next()) {
      numbers.add(tag.field);
      reader.skip(tag.wireType);
    }
    expect(numbers, [1, 4, 6, 7, 9, 14]);
  });

  test("an ordinary video means what the website's five answers do", () {
    final page = _read(_A.page());
    expect(page.cid, _A.cid);
    expect(page.detail, _web(_webView, VideoDetail.fromJson));
    expect(page.relation, _web(_webRelation, VideoRelation.fromJson));
    expect(page.uploader, _web(_webCard, UploaderCard.fromJson));
    expect(page.tags, _web(_webTags, (json) => [for (final tag in json! as List) VideoTag.fromJson(tag)]));
    final card = page.related.single;
    expect(card.trackId, 'TRACK-0001');
    final web = _web(
      _webRelated.replaceFirst('BVID', avToBv(90000001)),
      (json) => VideoCard.fromJson((json! as List).single),
    );
    expect(card, isNot(web), reason: 'the track id alone sets them apart');
    final without = _read(_A.page(related: [_A.relatedVideo(90000001, '相关视频一')])).related.single;
    expect(without, web);
  });

  test('several parts keep their order, names and lengths, and the first gives the shape', () {
    final detail = _read(_A.page(parts: [_A.part(11, '第一集', 212, width: 1080, height: 1920), _A.part(12, '第二集', 100)]))
        .detail;
    expect(detail.pages, const [
      VideoPage(cid: 11, page: 1, part: '第一集', duration: 212),
      VideoPage(cid: 12, page: 2, part: '第二集', duration: 100),
    ]);
    expect((detail.width, detail.height, detail.isVertical), (1080, 1920, true));
  });

  test('a file stored rotated shows upright', () {
    final detail = _read(_A.page(parts: [_A.part(11, '竖着拍', 10, rotate: 1)])).detail;
    expect((detail.width, detail.height, detail.isVertical), (1080, 1920, true));
  });

  group('a 合集', () {
    test('comes with its sections, counts and dates, this video with its own moment', () {
      final page = _read(
        _A.page(
          user: const [(4, 1)],
          modules: [
            _A.season([
              ('正片', [_A.episode(_A.aid, _A.cid, '第一集', '3小时前'), _A.episode(80433100, 137649300, '第二集', '2025年1月9日')]),
              ('特别篇', [_A.episode(80433200, 137649400, '番外', '2024年12月31日', seconds: 90)]),
            ], total: 3),
          ],
        ),
      );
      expect(page.relation!.seasonFav, isTrue);
      final season = page.detail.season!;
      expect((season.id, season.title, season.intro), (5001, '测试合集', '合集简介'));
      expect([for (final section in season.sections) (section.id, section.title)], [(6001, '正片'), (6002, '特别篇')]);
      final [first, second] = season.sections.first.episodes;
      expect((first.pubdate, first.dateText), (_A.pubdate, null));
      expect(
        second,
        SeasonEpisode(
          aid: 80433100,
          bvid: avToBv(80433100),
          cid: 137649300,
          title: '第二集',
          cover: 'https://i0.hdslb.com/bfs/archive/80433100.jpg',
          duration: 300,
          pubdate: second.pubdate,
          views: 2000,
          danmaku: 20,
        ),
      );
      DateTime day(SeasonEpisode episode) => DateTime.fromMillisecondsSinceEpoch(episode.pubdate * 1000);
      expect((day(second).year, day(second).month, day(second).day), (2025, 1, 9));
      final last = season.sections.last.episodes.single;
      expect((day(last).year, day(last).month, day(last).day, last.duration), (2024, 12, 31, 90));
    });

    test('split into a module for each section is one 合集', () {
      final season = _read(
        _A.page(
          modules: [
            _A.season([
              ('冰', [_A.episode(1, 11, '一', '2024年1月1日')]),
            ], total: 2),
            _A.season([
              ('火', [_A.episode(2, 12, '二', '2024年1月2日')]),
            ], total: 2),
          ],
        ),
      ).detail.season!;
      expect([for (final section in season.sections) section.title], ['冰', '火']);
    });

    Uint8List dated(String date, {int total = 1}) => _A.page(
      modules: [
        _A.season([
          ('正片', [_A.episode(1, 11, '一', date)]),
        ], total: total),
      ],
    );

    test('that came cut short is the website\'s', () {
      expect(() => _read(dated('2024年1月1日', total: 30)), _left('season cut short'));
    });

    for (final (text, whole, shown) in <(String, DateTime?, String?)>[
      ('3天前', null, '3天前'),
      ('4小时前', null, '4小时前'),
      ('刚刚', null, '刚刚'),
      ('昨天 12:30', null, '昨天 12:30'),
      ('1月9日', null, '1月9日'),
      ('2025年1月9日', DateTime(2025, 1, 9), null),
      ('2025年01月09日 12:30', DateTime(2025, 1, 9), null),
      ('2025-1-9', DateTime(2025, 1, 9), null),
      ('2025年13月9日', null, null),
      ('2025年2月30日', null, null),
      ('', null, null),
      ('  ', null, null),
      ('1760000000', null, null),
      ('3\u{fffd}前', null, null),
      ('-', null, null),
    ]) {
      test('has an episode dated "$text" ${whole != null ? 'on its day' : 'as ${shown ?? 'undated'}'}', () {
        final episode = _read(dated(text)).detail.season!.sections.single.episodes.single;
        expect(episode.dateText, shown);
        if (whole == null) {
          expect(episode.pubdate, 0);
        } else {
          final day = DateTime.fromMillisecondsSinceEpoch(episode.pubdate * 1000);
          expect(DateTime(day.year, day.month, day.day), whole);
        }
      });
    }

    test('episodes are equal only with the same date text', () {
      SeasonEpisode of(String text) => _read(dated(text)).detail.season!.sections.single.episodes.single;
      expect(of('3天前'), of('3天前'));
      expect(of('3天前').hashCode, of('3天前').hashCode);
      expect(of('3天前'), isNot(of('4天前')));
    });
  });

  test('staff come with what each did', () {
    final detail = _read(
      _A.page(
        modules: [
          (
            9,
            const <(int, Object)>[
              (1, <(int, Object)>[(1, 4242), (3, 'UP主'), (4, '演示UP主'), (5, 'https://i0.hdslb.com/a.jpg')]),
              (1, <(int, Object)>[(1, 43), (2, 1), (3, '剪辑'), (4, '另一位'), (5, 'https://i0.hdslb.com/b.jpg')]),
              (2, '创作团队'),
            ],
          ),
        ],
      ),
    ).detail;
    expect(detail.staff, const [
      StaffMember(mid: 4242, title: 'UP主', name: '演示UP主', face: 'https://i0.hdslb.com/a.jpg'),
      StaffMember(mid: 43, title: '剪辑', name: '另一位', face: 'https://i0.hdslb.com/b.jpg'),
    ]);
  });

  test('the music and the topics beside the tags are tags of their kind; other chips are not', () {
    (int, Object) chip(String name, String kind, [String id = '']) =>
        (1, <(int, Object)>[(3, name), (6, 'https://example.com'), (7, kind), if (id.isNotEmpty) (10, id)]);
    final tags = _read(
      _A.page(
        modules: [
          (28, [chip('发现《测试曲》', 'bgm', 'MA1'), chip('测试话题', 'topic', '222'), chip('必剪|同款音乐', 'bijian')]),
        ],
      ),
    ).tags;
    expect(tags, const [
      VideoTag(id: 0, name: '发现《测试曲》', kind: VideoTagKind.bgm),
      VideoTag(id: 222, name: '测试话题', kind: VideoTagKind.topic),
      VideoTag(id: 111, name: '测试标签', kind: VideoTagKind.normal),
    ]);
  });

  group('the marks', () {
    (int, Object) honour(int type, String text) => (7, <(int, Object)>[(3, text), (11, type)]);

    test('the notice under the counts, where either place has it', () {
      expect(_read(_A.page(about: _A.about(notice: '个人观点，仅供参考'))).detail.argueMessage, '个人观点，仅供参考');
      expect(_read(_A.page(modules: [honour(2, '内容存在争议')])).detail.argueMessage, '内容存在争议');
      expect(_read(_A.page(about: _A.about(notice: ' '))).detail.argueMessage, isNull);
    });

    test('a ranking, and the title\'s 活动 label', () {
      expect(_read(_A.page(modules: [honour(5, '全站排行榜最高第3名')])).detail.honor, '全站排行榜最高第3名');
      (int, Object) headline(int type) => (
        5,
        <(int, Object)>[
          (
            1,
            <(int, Object)>[
              (1, type),
              (9, const <(int, Object)>[(1, 'icon_name'), (2, '活动')]),
            ],
          ),
          (2, '测试视频'),
        ],
      );
      expect(_read(_A.page(modules: [headline(2)])).detail.honor, '活动');
      expect(_read(_A.page(modules: [headline(1)])).detail.honor, isNull);
    });

    test('one of a kind not known is the website\'s', () {
      expect(() => _read(_A.page(modules: [honour(3, '公告')])), _left('unknown honour'));
    });
  });

  group('the uploader', () {
    PhoneVideoPage of(List<(int, Object)> changes) {
      final changed = {for (final (field, _) in changes) field};
      return _read(
        _A.page(
          owner: [
            for (final (field, value) in _A.plainOwner)
              if (!changed.contains(field)) (field, value),
            ...changes,
          ],
        ),
      );
    }

    test('followed, each other\'s and 特别关注 are followed, on the card and the video alike', () {
      for (final (relation, followed) in [(1, false), (2, true), (3, false), (4, true), (5, true), (6, false)]) {
        final page = of([(7, relation)]);
        expect((page.uploader!.following, page.relation!.attention), (followed, followed), reason: '$relation');
      }
      expect(of([(6, 1)]).uploader!.following, isTrue);
      expect(of([(6, -999)]).uploader!.following, isFalse);
    });

    test('the badge: a person, an organisation, none, and none sent', () {
      expect(of([(13, const <(int, Object)>[])]).uploader!.official, OfficialKind.person);
      expect(
        of([
          (13, const <(int, Object)>[(1, 1)]),
        ]).uploader!.official,
        OfficialKind.organisation,
      );
      expect(
        of([
          (13, const <(int, Object)>[(1, -1)]),
        ]).uploader!.official,
        OfficialKind.none,
      );
      final none = _read(
        _A.page(
          owner: [
            for (final field in _A.plainOwner)
              if (field.$1 != 13) field,
          ],
        ),
      );
      expect(none.uploader!.official, OfficialKind.none);
    });

    test('a 大会员 that ran out has no badge, and a plain number of fans is used first', () {
      expect(
        of([
          (9, const <(int, Object)>[(1, 2)]),
        ]).uploader!.isVip,
        isFalse,
      );
      expect(of([(15, 475321)]).uploader!.fans, 475321);
    });
  });

  test('without the account\'s part nothing is said of it; the uploader\'s follow stands on its own', () {
    final page = _read(_A.page(account: false));
    expect(page.relation, isNull);
    expect(page.uploader!.following, isFalse);
    final empty = _read(_A.page(user: const [])).relation;
    expect(empty, const VideoRelation(like: false, dislike: false, favorite: false, attention: false, coins: 0));
    final silent = [
      for (final field in _A.plainOwner)
        if (field.$1 != 7) field,
    ];
    expect(_read(_A.page(owner: silent)).uploader, isNull);
    expect(_read(_A.page(owner: silent, user: const [(5, 1)])).uploader!.following, isTrue);
  });

  group('a count that comes as text', () {
    PhoneVideoPage fans(String text) =>
        _read(_A.page(owner: [for (final (field, value) in _A.plainOwner) (field, field == 4 ? text : value)]));

    for (final (text, count) in [
      ('410', 410),
      ('410粉丝', 410),
      ('1,234粉丝', 1234),
      ('1,234,567', 1234567),
      ('475.2万粉丝', 4752000),
      ('1.2亿粉丝', 120000000),
      ('-', 0),
      ('- ', 0),
    ]) {
      test('"$text" is $count', () => expect(fans(text).uploader!.fans, count));
    }

    for (final text in ['475.2K', '1.2M粉丝', '475.2K fans', '1.2千', '1.2萬粉丝', '粉丝', '1.2.3', '-5', '--', '999+']) {
      test('"$text" is none to guess at, and is not quoted', () {
        expect(
          () => fans(text),
          throwsA(isA<DecodeError>().having((error) => error.message, 'message', 'unreadable count')),
        );
      });
    }
  });

  test('ads, games, live rooms and 番剧 are not among the related', () {
    final related = _read(
      _A.page(
        related: [
          _A.relatedOther(5, 6),
          _A.relatedVideo(90000001, '相关视频一', trackId: 'TRACK-0001'),
          _A.relatedOther(4, 5),
          _A.relatedOther(6, 7),
          _A.relatedOther(2, 3),
          _A.relatedVideo(90000003, '一部番剧', goto: 'pgc'),
          _A.relatedVideo(90000002, '相关视频二'),
        ],
      ),
    ).related;
    expect([for (final card in related) (card.aid, card.trackId)], [(90000001, 'TRACK-0001'), (90000002, null)]);
    expect(_read(_A.page(related: const [])).related, isEmpty);
  });

  test('a module it has never heard of changes nothing', () {
    final odd = _A.page(
      modules: [
        (77, 'unknown'),
        (53, const <(int, Object)>[(1, 1)]),
      ],
      after: const [(40, 7)],
    );
    expect(_read(odd).detail, _read(_A.page()).detail);
  });

  test('what is no ordinary video is the website\'s', () {
    expect(
      () => _read(_A.page(supplement: 'type.googleapis.com/bilibili.app.viewunite.pgcanymodel.ViewPgcAny')),
      _left('not an ordinary video'),
    );
    expect(() => _read(_A.message(const [(8, 1)])), _left('no page'));
    expect(
      () => _read(
        _A.page(
          after: const [
            (9, <(int, Object)>[(1, 'https://www.bilibili.com/bangumi/play/ep1')]),
          ],
        ),
      ),
      _left('no page'),
    );
  });

  test('an answer cut short anywhere, or for another video, fails and quotes nothing', () {
    final whole = _A.page(about: _A.about(notice: '个人观点，仅供参考'));
    for (var end = 0; end < whole.length; end += 7) {
      Object? failure;
      try {
        _read(Uint8List.sublistView(whole, 0, end));
      } catch (error) {
        failure = error;
      }
      expect(failure, anyOf(isA<ProtobufError>(), isA<DecodeError>()), reason: 'cut at $end of ${whole.length}');
      for (final secret in ['80433022', 'TRACK', 'hdslb', '测试']) {
        expect('$failure', isNot(contains(secret)));
      }
    }
    expect(
      () => _read(whole, aid: 5),
      throwsA(isA<DecodeError>().having((error) => '$error', 'text', isNot(contains('80433022')))),
    );
  });
}
