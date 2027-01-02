import 'dart:typed_data';

import '../shared/protobuf_message.dart';
import '../shared/protobuf_writer.dart';
import 'bvid.dart';
import 'json.dart' show DecodeError;
import 'phone_call.dart';
import 'phone_facts.dart';
import 'phone_player_args.dart';
import 'search_models.dart';

/// The iPhone app's 综合 search, its message and its answer.
abstract final class PhoneSearch {
  static const method = 'bilibili.polymer.app.search.v1.Search/SearchAll';

  /// The rows a page holds, of every kind.
  static const _pageSize = 20;

  /// [after] is the last page's mark, null for the first page. [fromTrackId] is the grey word's own, when that word is
  /// what is searched. [offset] is the phone's from UTC.
  static Uint8List request({
    required String keyword,
    required PhoneFacts phone,
    required Duration offset,
    String? after,
    String? fromTrackId,
  }) => ProtobufWriter.of({
    1: keyword,
    8: offset.inHours == 0 ? null : offset.inHours,
    10: ProtobufWriter.of({1: _pageSize, 2: after}).data,
    11: phonePlayerArgs(phone, quality: 116),
    12: fromTrackId == null ? null : ProtobufWriter.of({1: 'from_trackid', 2: fromTrackId}).data,
  }).data;

  /// The page's videos; ads and every other card are left out. Throws [LeftToWebsite] for a first page without a row, so
  /// that the website is the one to say there is nothing.
  static SearchPage<SearchVideo> read(Uint8List answer, {required int page, String? after}) {
    final reply = ProtobufMessage(answer);
    final rows = reply.messages(4);
    if (rows.isEmpty && after == null) throw const LeftToWebsite('no rows');
    final trackId = reply.text(2);
    final cards = [
      for (final row in rows)
        if (row.message(37) case final card?) (row, card),
    ];
    final videos = [for (final (row, card) in cards) ?_video(row, card, trackId)];
    if (videos.isEmpty && cards.isNotEmpty) throw const DecodeError('no readable video');
    final next = reply.message(11)?.text(1) ?? '';
    // A mark that comes back unchanged would ask for the same page for ever.
    return SearchPage(items: videos, page: page, pages: page, next: rows.isEmpty || next == after ? '' : next);
  }

  static SearchVideo? _video(ProtobufMessage row, ProtobufMessage card, String pageTrackId) {
    final aid = int.tryParse(row.text(2)) ?? 0;
    if (aid <= 0) return null;
    final bvid = card.message(6)?.message(2)?.text(1) ?? '';
    final published = card.integer(23);
    final trackId = row.text(6).isEmpty ? pageTrackId : row.text(6);
    return SearchVideo(
      aid: aid,
      bvid: bvid.isEmpty ? avToBv(aid) : bvid,
      title: HighlightedText.parse(card.text(1)),
      author: card.text(10),
      mid: card.integer(14),
      face: SearchVideo.securePicture(card.text(22)),
      cover: SearchVideo.securePicture(card.text(2)),
      play: card.integer(8),
      danmaku: card.integer(9),
      duration: SearchVideo.secondsOf(card.text(12)),
      published: published > 0 ? DateTime.fromMillisecondsSinceEpoch(published * 1000) : null,
      trackId: trackId.isEmpty ? null : trackId,
    );
  }
}

/// The iPhone app's call for the grey word in the empty search field.
abstract final class PhoneDefaultWord {
  static const method = 'bilibili.app.interface.v1.Search/DefaultWords';

  /// As at launch, when 首页's field first asks.
  static Uint8List message() => ProtobufWriter.of({1: 1, 2: 2, 5: 'tm'}).data;

  static SearchDefaultWord read(Uint8List answer) {
    final reply = ProtobufMessage(answer);
    final (shown, word, trackId) = (reply.text(3), reply.text(4), reply.text(1));
    if (shown.isEmpty && word.isEmpty) throw const LeftToWebsite('no word');
    return SearchDefaultWord(
      keyword: word.isEmpty ? shown : word,
      showName: shown.isEmpty ? word : shown,
      trackId: trackId.isEmpty ? null : trackId,
    );
  }
}
