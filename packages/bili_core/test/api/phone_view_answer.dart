import 'dart:typed_data';

import 'package:bili_core/src/shared/protobuf_writer.dart';

/// Made-up `View/View` answers, built field by field. Nothing in them is a real video's.
abstract final class PhoneViewAnswer {
  static const aid = 80433022;
  static const bvid = 'BV1GJ411x7h7';
  static const cid = 137649199;
  static const mid = 4242;
  static const pubdate = 1760000000;
  static const method = '/bilibili.app.viewunite.v1.View/View';
  static const ugc = 'type.googleapis.com/bilibili.app.viewunite.ugcanymodel.ViewUgcAny';

  /// Each entry is a field's number and its value: an int, a text, bytes, or a message as more entries.
  static Uint8List message(List<(int, Object)> fields) {
    final writer = ProtobufWriter();
    for (final (field, value) in fields) {
      switch (value) {
        case int():
          writer.varint(field, value);
        case String():
          writer.string(field, value);
        case List<(int, Object)>():
          writer.bytes(field, message(value));
        case List<int>():
          writer.bytes(field, value);
        default:
          throw ArgumentError('$field');
      }
    }
    return writer.data;
  }

  static const plainOwner = <(int, Object)>[
    (3, '演示UP主'), (4, '47.5万粉丝'), (5, '410视频'), (7, 1), //
    (9, <(int, Object)>[(1, 2), (2, 1)]),
    (11, 'https://i0.hdslb.com/bfs/face/made-up.jpg'), (12, mid), (13, <(int, Object)>[]),
  ];

  static const tags = <(int, Object)>[
    (1, <(int, Object)>[(1, 111), (2, '测试标签'), (4, 'common')]),
  ];

  static const text = <(int, Object)>[
    (8, <(int, Object)>[(1, '视频简介 '), (2, 1)]),
    (8, <(int, Object)>[(1, '测试用户'), (2, 2), (3, 'bilibili://space/42'), (4, 42)]),
  ];

  static (int, Object) part(int cid, String name, int seconds, {int width = 1920, int height = 1080, int rotate = 0}) =>
      (
        5,
        <(int, Object)>[
          (1, cid), (2, name), (3, seconds), //
          (5, <(int, Object)>[(1, width), (2, height), if (rotate != 0) (3, rotate)]),
        ],
      );

  static (int, Object) episode(int aid, int cid, String title, String date, {int seconds = 300}) => (
    4,
    <(int, Object)>[
      (1, aid), (2, aid), (3, cid), (4, title), (5, 'https://i0.hdslb.com/bfs/archive/$aid.jpg'), (6, date), //
      (7, <(int, Object)>[(1, cid), (2, title), (3, seconds)]),
      (8, <(int, Object)>[(1, 2000), (2, '2000')]),
      (9, <(int, Object)>[(1, 20), (2, '20')]),
      (13, seconds),
    ],
  );

  /// One module of the 合集 5001; [total] is how many videos all of its modules hold.
  static (int, Object) season(List<(String, List<(int, Object)>)> sections, {required int total}) => (
    16,
    <(int, Object)>[
      (1, 5001), (2, '测试合集'), //
      for (final (index, (title, episodes)) in sections.indexed)
        (5, <(int, Object)>[(1, 6001 + index), (2, title), ...episodes]),
      (7, <(int, Object)>[(1, '测试合集'), (2, '合集简介')]),
      (8, total),
    ],
  );

  static (int, Object) relatedVideo(int aid, String title, {String? trackId, String goto = 'video'}) => (
    1,
    <(int, Object)>[
      (1, 1),
      (
        2,
        <(int, Object)>[
          (1, 605), (2, 137650001), //
          (3, <(int, Object)>[(1, 1920), (2, 1080)]),
          (
            4,
            <(int, Object)>[
              (1, <(int, Object)>[(1, 50000), (2, '5万')]),
              (2, <(int, Object)>[(2, '-')]),
              (7, 1500),
            ],
          ),
        ],
      ),
      (
        12,
        <(int, Object)>[
          (1, title), (3, 'https://i0.hdslb.com/bfs/archive/$aid.jpg'), //
          (4, 'bilibili://$goto/$aid?made=up'),
          if (trackId != null) (5, trackId),
          (11, <(int, Object)>[(3, '另一个UP'), (11, 'https://i0.hdslb.com/bfs/face/other.jpg'), (12, 77)]),
          (12, aid),
        ],
      ),
    ],
  );

  /// An ad (5), a game (4), a live room (6) or a 番剧 (2).
  static (int, Object) relatedOther(int type, int field) => (
    1,
    <(int, Object)>[
      (1, type), (field, <(int, Object)>[(1, 1)]), //
      (12, <(int, Object)>[(1, '立即下载'), (4, 'https://example.com'), (5, 'AD-TRACK'), (12, 7)]),
    ],
  );

  static List<(int, Object)> about({
    List<(int, Object)> tags = tags,
    List<(int, Object)> text = text,
    String? notice,
    int pubdate = pubdate,
  }) => [
    ...tags,
    (7, pubdate),
    ...text,
    if (notice != null) (9, <(int, Object)>[(1, 'made-up-icon'), (2, notice)]),
  ];

  /// [modules] are the introduction's beside the description and the related list, each a module's own field. Without
  /// [account] the answer leaves out what the account did.
  static Uint8List page({
    int aid = aid,
    List<(int, Object)>? about,
    List<(int, Object)>? user,
    bool account = true,
    List<(int, Object)> owner = plainOwner,
    List<(int, Object)>? parts,
    List<(int, Object)> modules = const [],
    List<(int, Object)>? related,
    String supplement = ugc,
    List<(int, Object)> after = const [],
  }) => message([
    (
      2,
      <(int, Object)>[
        (1, aid), (2, cid), (3, 312), //
        (
          4,
          <(int, Object)>[
            (1, <(int, Object)>[(1, 123456), (2, '12.3万'), (3, '12.3万播放')]),
            (2, <(int, Object)>[(1, 321), (2, '321')]),
            (3, 456), (4, 7890), (5, 2345), (6, 678), (7, 9131), //
          ],
        ),
        if (aid == PhoneViewAnswer.aid) (5, bvid),
        (6, 1), (8, 'https://i0.hdslb.com/bfs/archive/cover.jpg'), (10, '测试视频'), //
      ],
    ),
    if (account) (3, user ?? const <(int, Object)>[(1, 1), (2, 1), (3, 2)]),
    (4, owner),
    (
      5,
      <(int, Object)>[
        (
          1,
          <(int, Object)>[
            (1, 1),
            (
              2,
              <(int, Object)>[
                (1, '简介'), //
                (2, <(int, Object)>[(1, 4), (3, about ?? PhoneViewAnswer.about())]),
                for (final module in modules) (2, <(int, Object)>[(1, 99), module]),
                (
                  2,
                  <(int, Object)>[
                    (1, 28),
                    (22, related ?? <(int, Object)>[relatedVideo(90000001, '相关视频一', trackId: 'TRACK-0001')]),
                  ],
                ),
              ],
            ),
          ],
        ),
        (
          1,
          const <(int, Object)>[
            (1, 2),
            (3, <(int, Object)>[(2, '评论')]),
          ],
        ),
      ],
    ),
    (
      6,
      <(int, Object)>[
        (1, supplement),
        (2, parts ?? <(int, Object)>[part(cid, '测试视频', 312)]),
      ],
    ),
    ...after,
  ]);
}
