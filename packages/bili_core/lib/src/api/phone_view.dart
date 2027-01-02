import 'dart:convert';
import 'dart:typed_data';

import '../danmaku/protobuf_reader.dart';
import '../shared/protobuf_writer.dart';
import 'action_models.dart';
import 'bvid.dart';
import 'feed_models.dart' show parseCountText;
import 'json.dart' show DecodeError;
import 'models.dart';
import 'phone_facts.dart';
import 'phone_video_page.dart';
import 'play_source.dart';
import 'video_models.dart';

/// An answer that is whole but holds something only the website says in full, [why] in fixed words.
final class LeftToWebsite implements Exception {
  const LeftToWebsite(this.why);

  final String why;

  @override
  String toString() => 'LeftToWebsite($why)';
}

/// The iPhone app's call for a video page, its message and its answer (docs/reference/official-iphone-calls.md,
/// "Opening a video").
abstract final class PhoneView {
  static const method = 'bilibili.app.viewunite.v1.View/View';

  /// [sessionId] is 32 hex characters, new for each open.
  static Uint8List request({
    required int aid,
    required int quality,
    required PlaySource source,
    required PhoneFacts phone,
    required String sessionId,
  }) {
    Uint8List pair(String key, String value) => ProtobufWriter.of({1: key, 2: value}).data;
    String? named(String? text) => text == null || text.isEmpty ? null : text;
    final player = ProtobufWriter()
      ..varint(1, quality)
      ..varint(3, _fnval)
      ..varint(5, 1)
      ..varint(7, 1)
      ..bytes(8, pair('short_edge', '${phone.shortEdge}'))
      ..bytes(8, pair('long_edge', '${phone.longEdge}'));
    return ProtobufWriter.of({
      1: aid,
      3: named(source.from),
      4: source.spmid,
      5: named(source.fromSpmid),
      6: sessionId,
      7: player.data,
      8: named(source.trackId),
      9: pair('autoplay', '0'),
      14: 'normal',
    }).data;
  }

  static const _fnval = 17364;

  /// Throws [LeftToWebsite] for a video the website must answer for, and a [DecodeError] or [ProtobufError] for an
  /// answer that isn't a page of [aid]. None of them quotes the answer.
  static PhoneVideoPage read(Uint8List answer, {required int aid}) {
    final reply = _Message(answer);
    final supplement = reply.message(6);
    if (reply.integer(8) != 0 || (reply.message(9)?.text(1) ?? '').isNotEmpty) throw const LeftToWebsite('no page');
    if (supplement != null && !supplement.text(1).endsWith('.ViewUgcAny')) {
      throw const LeftToWebsite('not an ordinary video');
    }
    final arc = _need(reply.message(2), 'video');
    final owner = _need(reply.message(4), 'uploader');
    if (arc.integer(1) != aid) throw const DecodeError('another video');
    if (owner.integer(12) == 0) throw const DecodeError('missing uploader mid');

    final introduction = reply.message(5)?.messages(1).where((tab) => tab.integer(1) == 1).firstOrNull?.message(2);
    final modules = _need(introduction, 'introduction').messages(2);
    List<_Message> module(int field) => [for (final module in modules) ?module.message(field)];
    final about = _need(module(3).firstOrNull, 'description');
    final pubdate = about.integer(7);
    if (pubdate == 0) throw const DecodeError('missing pubdate');

    final parts = supplement?.message(2)?.messages(5) ?? const [];
    if (parts.isEmpty) throw const DecodeError('missing parts');
    final shape = _need(parts.first.message(5), 'dimension');
    final rotated = shape.integer(3) == 1;
    final description = _description(about.messages(8));
    final (:honor, :notice) = _marks(module(7), module(5));
    final notices = [about.message(9)?.text(2) ?? '', notice ?? ''].where((text) => text.trim().isNotEmpty);
    final counts = arc.message(4);

    final user = reply.message(3);
    final following =
        _followed.contains(owner.integer(7)) || owner.integer(6) == 1 || (user != null && user.integer(5) == 1);

    return PhoneVideoPage(
      cid: arc.integer(2),
      detail: VideoDetail(
        bvid: arc.text(5).isEmpty ? avToBv(aid) : arc.text(5),
        aid: aid,
        title: arc.text(10),
        cover: arc.text(8),
        pubdate: pubdate,
        duration: arc.integer(3),
        desc: [for (final part in description) part.mentionMid == null ? part.text : '@${part.text}'].join(),
        descParts: description,
        copyright: arc.integer(6),
        owner: VideoOwner(mid: owner.integer(12), name: owner.text(3), face: owner.text(11)),
        stat: VideoStat(
          view: _count(counts?.message(1)),
          danmaku: _count(counts?.message(2)),
          reply: counts?.integer(3) ?? 0,
          favorite: counts?.integer(4) ?? 0,
          coin: counts?.integer(5) ?? 0,
          share: counts?.integer(6) ?? 0,
          like: counts?.integer(7) ?? 0,
        ),
        pages: [
          for (final (index, part) in parts.indexed)
            VideoPage(
              cid: part.number(1) ?? (throw const DecodeError('missing cid')),
              page: index + 1,
              part: part.text(2),
              duration: part.integer(3),
            ),
        ],
        season: _season(module(16), aid: aid, pubdate: pubdate),
        staff: [
          for (final staff in module(9))
            for (final member in staff.messages(1))
              StaffMember(mid: member.integer(1), title: member.text(3), name: member.text(4), face: member.text(5)),
        ],
        width: shape.integer(rotated ? 2 : 1),
        height: shape.integer(rotated ? 1 : 2),
        honor: honor,
        redirectURL: null,
        argueMessage: notices.firstOrNull,
      ),
      relation: VideoRelation(
        like: (user?.integer(2) ?? 0) != 0,
        dislike: (user?.integer(6) ?? 0) != 0,
        favorite: (user?.integer(1) ?? 0) != 0,
        attention: following,
        coins: user?.integer(3) ?? 0,
        seasonFav: (user?.integer(4) ?? 0) != 0,
      ),
      uploader: UploaderCard(
        mid: owner.integer(12),
        name: owner.text(3),
        face: owner.text(11),
        fans: owner.number(15) ?? _shownCount(owner, 4, 'fans'),
        videos: _shownCount(owner, 5, 'videos'),
        isVip: owner.message(9)?.integer(2) == 1,
        following: following,
        // A person's 0 is left out of the message, so an empty one is verified and a missing one isn't.
        official: switch (owner.message(13)?.integer(1)) {
          0 => OfficialKind.person,
          1 => OfficialKind.organisation,
          _ => OfficialKind.none,
        },
      ),
      tags: _tags(about.messages(1), [for (final chips in module(28)) ...chips.messages(1)]),
      related: [
        for (final list in module(22))
          for (final card in list.messages(1)) ?_card(card),
      ],
    );
  }

  /// `attention_relation`: followed, each other's, 特别关注.
  static const _followed = {2, 4, 5};

  static _Message _need(_Message? message, String what) => message ?? (throw DecodeError('missing $what'));

  /// A `StatInfo`: the number, or its text ("1.2万") where it comes alone.
  static int _count(_Message? info) => info == null ? 0 : info.number(1) ?? parseCountText(info.text(2));

  /// A count that comes only as shown ("475.2万粉丝").
  static int _shownCount(_Message message, int field, String what) {
    final text = message.text(field);
    return text.isEmpty ? throw DecodeError('missing $what') : parseCountText(text);
  }

  /// The name of a mention comes without its @, as the website's does.
  static List<DescPart> _description(List<_Message> parts) => [
    for (final part in parts)
      if (part.text(1) case final text when text.isNotEmpty)
        DescPart(text: text, mentionMid: part.integer(2) == 2 ? part.integer(4) : null),
  ];

  /// [honor] is a ranking or the title's 活动 label, [notice] the line under the counts.
  static ({String? honor, String? notice}) _marks(List<_Message> honours, List<_Message> headlines) {
    String? honor;
    String? notice;
    for (final mark in honours) {
      final text = mark.text(3);
      switch (mark.integer(11)) {
        case 2 when text.isNotEmpty:
          notice ??= text;
        case >= 5 && <= 10 when text.isNotEmpty:
          honor ??= text;
        default:
          throw const LeftToWebsite('unknown honour');
      }
    }
    for (final headline in headlines) {
      final label = headline.message(1);
      if (label == null || label.integer(1) != 2) continue;
      final name = label.messages(9).where((entry) => entry.text(1) == 'icon_name').firstOrNull?.text(2) ?? '';
      honor ??= name.isEmpty ? '活动' : name;
    }
    return (honor: honor, notice: notice);
  }

  /// A 合集's sections come as one module or as one each. An episode's date comes only as text, except this video's own.
  static UgcSeason? _season(List<_Message> modules, {required int aid, required int pubdate}) {
    final first = modules.firstOrNull;
    if (first == null) return null;
    final sections = [
      for (final module in modules)
        if (module.integer(1) == first.integer(1)) ...module.messages(5),
    ];
    final held = sections.fold(0, (sum, section) => sum + section.messages(4).length);
    if (first.number(8) case final said? when said != held) throw const LeftToWebsite('season cut short');
    return UgcSeason(
      id: first.integer(1),
      title: first.text(2),
      intro: first.message(7)?.text(2) ?? '',
      sections: [
        for (final section in sections)
          SeasonSection(
            id: section.integer(1),
            title: section.text(2),
            episodes: [for (final episode in section.messages(4)) ?_episode(episode, aid: aid, pubdate: pubdate)],
          ),
      ],
    );
  }

  /// Null for one without a video or a part to play; [aid]'s own has the moment [pubdate].
  static SeasonEpisode? _episode(_Message episode, {required int aid, required int pubdate}) {
    final (video, cid) = (episode.integer(2), episode.integer(3));
    if (video <= 0 || cid <= 0) return null;
    final date = video == aid ? (unix: pubdate, text: null) : _published(episode.text(6));
    return SeasonEpisode(
      aid: video,
      bvid: avToBv(video),
      cid: cid,
      title: episode.text(4),
      cover: episode.text(5),
      // Every part's seconds together; the part's own stand in.
      duration: episode.number(13) ?? episode.message(7)?.integer(3) ?? 0,
      pubdate: date.unix,
      dateText: date.text,
      views: _count(episode.message(8)),
      danmaku: _count(episode.message(9)),
    );
  }

  static final _date = RegExp(r'^(\d{4})[年/.-](\d{1,2})[月/.-](\d{1,2})(?!\d)');

  /// "3天前", "昨天 12:30", "1月9日": Chinese and figures, nothing garbled.
  static final _readable = RegExp(r'^[\d\s:]*[\u4e00-\u9fff][\u4e00-\u9fff\d\s:]*$');

  /// An episode's date text: a whole date as the phone's own noon of that day, so the page shows the same date; any
  /// other readable one as it came; neither for the rest.
  static ({int unix, String? text}) _published(String text) {
    const none = (unix: 0, text: null);
    final said = text.trim();
    if (_date.firstMatch(said) case final match?) {
      final [year, month, day] = [for (var group = 1; group <= 3; group++) int.parse(match[group]!)];
      final noon = DateTime(year, month, day, 12);
      // A 13th month would roll over into the next year.
      return noon.month == month && noon.day == day ? (unix: noon.millisecondsSinceEpoch ~/ 1000, text: null) : none;
    }
    return _readable.hasMatch(said) ? (unix: 0, text: said) : none;
  }

  /// The music and the topics come apart from the tags, as [chips] of several kinds.
  static List<VideoTag> _tags(List<_Message> tags, List<_Message> chips) => [
    for (final chip in chips)
      if ((_kinds[chip.text(7)], chip.text(3)) case (final kind?, final name) when name.isNotEmpty)
        VideoTag(id: int.tryParse(chip.text(10)) ?? 0, name: name, kind: kind),
    for (final tag in tags)
      if (tag.text(2) case final name when name.isNotEmpty)
        VideoTag(id: tag.integer(1), name: name, kind: _kinds[tag.text(4)] ?? VideoTagKind.normal),
  ];

  static const _kinds = {'topic': VideoTagKind.topic, 'bgm': VideoTagKind.bgm};

  /// Null for an ad, a game, a live room, a 番剧, or a card that leads anywhere but a video.
  static VideoCard? _card(_Message card) {
    final (av, info) = (card.message(2), card.message(12));
    if (card.integer(1) != 1 || av == null || info == null) return null;
    final aid = info.integer(12);
    if (aid <= 0 || !info.text(4).startsWith('bilibili://video/')) return null;
    final (shape, counts, author, trackId) = (av.message(3), av.message(4), info.message(11), info.text(5));
    final rotated = shape?.integer(3) == 1;
    return VideoCard(
      aid: aid,
      bvid: avToBv(aid),
      cid: av.integer(2),
      title: info.text(1),
      cover: info.text(3),
      duration: av.integer(1),
      ownerMid: author?.integer(12) ?? 0,
      ownerName: author?.text(3) ?? '',
      ownerFace: author?.text(11) ?? '',
      views: _count(counts?.message(1)),
      danmaku: _count(counts?.message(2)),
      likes: counts?.integer(7) ?? 0,
      width: shape?.integer(rotated ? 2 : 1) ?? 0,
      height: shape?.integer(rotated ? 1 : 2) ?? 0,
      replies: counts?.integer(3) ?? 0,
      favourites: counts?.integer(4) ?? 0,
      coins: counts?.integer(5) ?? 0,
      shares: counts?.integer(6) ?? 0,
      trackId: trackId.isEmpty ? null : trackId,
    );
  }
}

/// A message's fields by number; a repeated one's last value stands for it, as protobuf reads it.
final class _Message {
  _Message(Uint8List data) {
    final reader = ProtobufReader(data);
    for (var tag = reader.next(); tag != null; tag = reader.next()) {
      final (:field, :wireType) = tag;
      switch (wireType) {
        case 0:
          _numbers[field] = reader.varint();
        case 2:
          (_bytes[field] ??= []).add(reader.lengthDelimited());
        default:
          reader.skip(wireType);
      }
    }
  }

  final _numbers = <int, int>{};
  final _bytes = <int, List<Uint8List>>{};

  int? number(int field) => _numbers[field];

  /// 0 when absent, as protobuf leaves a 0 out.
  int integer(int field) => _numbers[field] ?? 0;

  String text(int field) {
    final bytes = _bytes[field]?.last;
    return bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
  }

  _Message? message(int field) {
    final bytes = _bytes[field]?.last;
    return bytes == null ? null : _Message(bytes);
  }

  List<_Message> messages(int field) => [for (final bytes in _bytes[field] ?? const <Uint8List>[]) _Message(bytes)];
}
