import 'package:bili_core/api.dart'
    show
        DescPart,
        OfficialKind,
        StaffMember,
        UgcSeason,
        UploaderCard,
        VideoCard,
        VideoDetail,
        VideoOwner,
        VideoStat,
        VideoTag,
        VideoTagKind;
import 'package:bilifast/shared/pad_island.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/intro/intro_tab.dart';
import 'package:bilifast/video/page_details.dart';
import 'package:bilifast/video/pad/pad_body.dart';
import 'package:bilifast/video/player_session.dart' show Episode;
import 'package:flutter/widgets.dart';

import '../../support/fake_video_actions.dart';

VideoDetail padDetail({
  String bvid = 'BV1Fk4x7NqTz',
  int pubdate = 0,
  String? honor = '活动',
  String? notice,
  UgcSeason? season,
  List<StaffMember> staff = const [],
}) => VideoDetail(
  bvid: bvid,
  aid: 1,
  title: '小猫们找朋友大会：深林山洞篇【AI全城创作者】',
  cover: '',
  pubdate: pubdate,
  duration: 254,
  desc: 'qwnrt?',
  descParts: const [DescPart(text: 'qwnrt?')],
  copyright: 1,
  owner: const VideoOwner(mid: 7, name: '山顶小松鼠', face: ''),
  stat: const VideoStat(view: 597000, danmaku: 77, reply: 63, favorite: 3741, coin: 176, share: 475, like: 3959),
  pages: const [],
  season: season,
  staff: staff,
  width: 1920,
  height: 1080,
  honor: honor,
  redirectURL: null,
  argueMessage: notice,
);

const padUploader = UploaderCard(
  mid: 7,
  name: '山顶小松鼠',
  face: '',
  fans: 21000,
  videos: 519,
  isVip: false,
  following: false,
  official: OfficialKind.none,
);

const padTags = [
  VideoTag(id: 1, name: '乐乐', kind: VideoTagKind.normal),
  VideoTag(id: 2, name: '小蛙', kind: VideoTagKind.normal),
  VideoTag(id: 3, name: 'AI游戏全世界', kind: VideoTagKind.normal),
  VideoTag(id: 4, name: 'AI全城创作者', kind: VideoTagKind.topic),
  VideoTag(id: 5, name: '山洞里的歌', kind: VideoTagKind.bgm),
];

const padSeason = UgcSeason(id: 1, title: '小猫们跳房子大会', intro: '', sections: []);

const padEpisodes = [
  Episode(bvid: 'BV1e1', cid: 1, title: '东边果园篇', current: false, duration: 255),
  Episode(bvid: 'BV1Fk4x7NqTz', cid: 2, title: '深林山洞篇', current: true, duration: 254),
];

FakeVideoActions padActions() => FakeVideoActions(likeCount: 3959, coinCount: 176, favCount: 3741, shareCount: 475);

VideoCard padCard(String bvid, String title, String owner, int views, int danmaku, int duration) => VideoCard(
  aid: 2,
  bvid: bvid,
  cid: 3,
  title: title,
  cover: '',
  duration: duration,
  ownerMid: 4,
  ownerName: owner,
  views: views,
  danmaku: danmaku,
  likes: 1,
);

final padRelated = [
  padCard('BV1r1', '小猫们跳房子大会–东边果园篇【AI全城创作者】', '木子_', 1703000, 679, 255),
  padCard('BV1r2', '从头到尾 细说小猫们', '云云书架s', 54000, 187, 206),
  padCard('BV1r3', '小猫们跳房子大会–旧城车站篇【AI全城创作者】', '木子_', 5585000, 1667, 270),
  padCard('BV1r4', '小妹帮爸爸做午饭', '午后小狗', 248000, 184, 64),
  padCard('BV1r5', '石头', '河边dot', 119000, 67, 61),
];

/// The video page's cards round [IntroHead] and the related videos, at their places on a screen of [screen]:
/// sideways the info card under a 16:9 player and 推荐's card at the right, upright one card holding [IntroTab].
Widget padCards({
  required Size screen,
  required IntroContent content,
  required PageDetails details,
  ValueChanged<VideoCard>? onOpen,
  ValueChanged<VideoCard>? onWatchLater,
}) {
  const margin = PadIslandTheme.margin, top = PadIslandTheme.top;
  final sideways = screen.width > screen.height;
  final width = screen.width - margin * 2 - (sideways ? PadIslandTheme.sideWidth + margin : 0);
  final cardTop = top + width * 9 / 16 + margin;
  void openNothing(String _) {}
  final column = PadIslandTheme.switchInset + PadIslandTheme.switchHeight + PadIslandTheme.switchBottom;
  return ColoredBox(
    color: PadIslandTheme.page,
    child: Stack(
      children: [
        if (sideways) ...[
          Positioned(
            left: margin,
            width: width,
            top: cardTop,
            bottom: margin,
            child: PadIsland(
              child: SingleChildScrollView(
                primary: false,
                child: IntroHead(
                  content: content,
                  details: details,
                  onSeek: (_) {},
                  onOpenVideo: openNothing,
                  onPlayEpisode: (_) {},
                  onOpenEpisodes: () {},
                  trailing: const PadDanmakuEntry(player: null, danmaku: null),
                ),
              ),
            ),
          ),
          Positioned(
            right: margin,
            width: PadIslandTheme.sideWidth,
            top: top,
            bottom: margin,
            child: PadIsland(
              child: Padding(
                padding: EdgeInsets.only(top: column),
                child: PadRelatedColumn(
                  cards: content.related,
                  onOpen: onOpen ?? (_) {},
                  onWatchLater: onWatchLater ?? (_) {},
                ),
              ),
            ),
          ),
        ] else
          Positioned(
            left: margin,
            right: margin,
            top: cardTop,
            bottom: margin,
            child: PadIsland(
              child: Padding(
                padding: EdgeInsets.only(top: column),
                child: IntroTab(
                  content: content,
                  details: details,
                  onSeek: (_) {},
                  onOpenVideo: openNothing,
                  onPlayEpisode: (_) {},
                  onOpenEpisodes: () {},
                  onOpenRelated: onOpen ?? (_) {},
                  onWatchLater: onWatchLater ?? (_) {},
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
