import 'dart:convert';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/shared/protobuf_message.dart';
import 'package:bili_core/src/shared/protobuf_writer.dart';

// Every id, name and address here is made up.
const phoneHistory = '/bilibili.app.interface.v1.History/CursorV2';
const webHistory = '/x/web-interface/history/cursor';
const phoneFolders = '/x/v3/fav/tab/my_fav';
const webFolders = '/x/v3/fav/folder/created/list';
const webFolderVideos = '/x/v3/fav/resource/list';

/// A video the account watched, which both sides can answer with.
final class Watched {
  const Watched(this.aid, {required this.viewAt, this.progress = 30, this.gone = false, this.live = false});

  final int aid;
  final int viewAt;
  final int progress;
  final bool gone;
  final bool live;

  Uint8List get official => ProtobufWriter.of({
    if (live)
      4: ProtobufWriter.of({1: 'http://i0.hdslb.com/live.jpg', 2: '主播'}).data
    else
      1: ProtobufWriter.of({
        1: 'http://i0.hdslb.com/$aid.jpg',
        2: progress,
        if (!gone) 3: 300,
        4: 'UP$aid',
        5: 500 + aid,
        if (!gone) 7: 1000 + aid,
        8: 1,
        11: avToBv(aid),
        if (gone) 16: 1,
      }).data,
    6: '视频$aid',
    8: viewAt,
    9: aid,
    10: aid,
    11: live ? 'live' : 'archive',
    12: live ? 4 : 3,
    13: ProtobufWriter.of({1: 1}).data,
  }).data;

  Map<String, Object> get web => {
    'kid': aid,
    'title': '视频$aid',
    'cover': 'http://i0.hdslb.com/$aid.jpg',
    'author_name': 'UP$aid',
    'author_mid': 500 + aid,
    'author_face': 'http://i0.hdslb.com/face.jpg',
    'progress': progress,
    'duration': gone ? 0 : 300,
    'view_at': viewAt,
    'history': {
      'oid': aid,
      'bvid': avToBv(aid),
      'business': live ? 'live' : 'archive',
      if (!gone) 'cid': 1000 + aid,
      'dt': 1,
    },
  };
}

/// Bilibili with one account's lists, answered on both the iPhone app's side and the website's, and every request kept.
final class ListsHttp implements HTTPTransport {
  List<Watched> watched = const [];
  int pageSize = 3;

  /// The JSON `data` of a REST path.
  final data = <String, Object?>{};

  /// What is answered instead, by path; null passes the request on.
  HTTPResponse? Function(HTTPRequest request)? instead;

  final asked = <HTTPRequest>[];

  List<String> get paths => [for (final request in asked) request.url.path];

  static HTTPResponse grpc(HTTPRequest request, List<int> message) => HTTPResponse(
    status: 200,
    headers: const {'grpc-status': '0'},
    body: GrpcFrame.encode(message),
    finalURL: request.url,
  );

  static HTTPResponse status(HTTPRequest request, int status) =>
      HTTPResponse(status: status, headers: const {}, body: Uint8List(0), finalURL: request.url);

  static HTTPResponse json(HTTPRequest request, Object? data, {int code = 0}) => HTTPResponse(
    status: 200,
    headers: const {},
    body: utf8.encode(jsonEncode({'code': code, 'message': '$code', 'data': data})),
    finalURL: request.url,
  );

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    if (instead?.call(request) case final answer?) return answer;
    return switch (request.url.path) {
      phoneHistory => grpc(request, _officialPage(request)),
      webHistory => json(request, _webPage(request.url.queryParameters)),
      final path when data.containsKey(path) => json(request, data[path]),
      _ => status(request, 404),
    };
  }

  /// As the app's list goes on: by the time alone.
  List<int> _officialPage(HTTPRequest request) {
    final cursor = ProtobufMessage(GrpcFrame.decode(request.body!)).message(1)!;
    final after = cursor.number(1);
    if (after != null && cursor.integer(2) != 3) throw StateError('a cursor of no video');
    final from = after == null ? 0 : watched.indexWhere((row) => row.viewAt < after);
    final rows = from < 0 ? const <Watched>[] : watched.sublist(from, min(from + pageSize, watched.length));
    return ProtobufWriter.of({
      2: rows.isEmpty ? null : ProtobufWriter.of({1: rows.last.viewAt, 2: rows.last.live ? 4 : 3}).data,
      3: rows.isNotEmpty && rows.last != watched.last ? 1 : 0,
    }).data.followedBy([
      for (final row in rows) ...ProtobufWriter.of({1: row.official}).data,
    ]).toList();
  }

  /// As the website's goes on: after the very row its `max` and `view_at` name.
  Map<String, Object> _webPage(Map<String, String> query) {
    final (aid, viewAt) = (int.parse(query['max']!), int.parse(query['view_at']!));
    final from = viewAt == 0 ? 0 : watched.indexWhere((row) => row.aid == aid && row.viewAt == viewAt) + 1;
    if (viewAt != 0 && from == 0) throw StateError('a cursor that names no row');
    final rows = watched.sublist(from, min(from + pageSize, watched.length));
    return {
      'cursor': {'max': rows.lastOrNull?.aid ?? 0, 'view_at': rows.lastOrNull?.viewAt ?? 0, 'ps': pageSize},
      'list': [for (final row in rows) row.web],
    };
  }

  /// A folder as `my_fav` lists it, its videos under a key of no public name.
  static Map<String, Object?> folder(
    int fid,
    String title, {
    required int count,
    int attr = 2,
    List<Map<String, Object?>>? videos,
    String cover = '',
  }) => {
    'id': fid ~/ 100,
    'fid': fid,
    'mid': 7,
    'attr': attr,
    'title': title,
    'cover': cover,
    'media_count': count,
    'type': 2,
    'preview_by_any_name': videos,
  };

  static Map<String, Object?> video(int oid, {String? cover, int otype = 2, bool invalid = false}) => {
    'oid': oid,
    'otype': otype,
    'title': '收藏$oid',
    'cover': cover ?? 'http://i2.hdslb.com/$oid.jpg',
    'duration': 61,
    'upper': {'mid': 500, 'name': 'UP主'},
    'is_invalid': invalid,
    'cnt_info': null,
  };
}

/// A client of the account [mid], holding a token of [identity].
BiliClient listsClient(
  ListsHttp http, {
  OfficialIdentity identity = OfficialIdentity.iphone,
  int mid = 7,
  LogSink? sink,
}) {
  final client =
      BiliClient(
          transport: http,
          cookies: CookieJar({'SESSDATA': 's', 'bili_jct': 'j', 'DedeUserID': '$mid', 'buvid3': 'b3', 'buvid4': 'b4'}),
          logger: switch (sink) {
            null => Logger(session: 'test'),
            _ => Logger(session: 'test')..add(sink),
          },
        )
        ..appBuvid = 'Y0000123456789ABCDEF0123456789ABCDEF'
        ..appToken = AppToken(
          accessToken: 'MADE-UP-ACCESS',
          refreshToken: 'MADE-UP-REFRESH',
          mid: mid,
          expiresAt: DateTime.utc(2099),
          identity: identity,
        );
  return client
    ..ticketStore = TicketStore(
      client,
      fingerprintId: '00112233445566778899AABBCCDDEEFF202701020304050123456789ABCDEF0E',
      saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: mid),
    );
}
