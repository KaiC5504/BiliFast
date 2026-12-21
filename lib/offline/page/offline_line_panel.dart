import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../../player/bili_player.dart' show PlayerStatus;
import '../../player_ui/panels/panel_parts.dart' show PanelReveal;
import '../../shared/theme.dart';
import '../../video/player_session.dart' show Episode, SessionPlaylist;
import '../../video/queue/queue_row.dart';
import '../../video/queue/queue_sheet.dart' show QueueOrderControl;
import 'offline_line_list.dart';

/// Landscape's 选集 on an offline page playing through a line of 离线缓存 (a 收藏夹, a 合集 or a video in parts), as
/// landscape's queue draws a 收藏夹 (298): [header] with the line's order control, the parts in its order with the
/// covers saved on the phone and their sizes in place of the counts, the one playing pink after the bars, and
/// 内容到底啦, without ⋮. It opens on the one playing, and again after the order turns.
class OfflineLinePanel extends StatelessWidget {
  const OfflineLinePanel({
    super.key,
    required this.playlist,
    required this.playing,
    required this.status,
    required this.header,
    required this.reveal,
    required this.onPlay,
  });

  final SessionPlaylist playlist;

  /// The part on the player; its row is pink.
  final int? playing;
  final ValueListenable<PlayerStatus>? status;

  /// 298's black header, [order] at its right.
  final Widget Function(Widget order) header;
  final OfflineLineReveal reveal;

  /// The playlist's episode for the row tapped, playing or not.
  final ValueChanged<Episode> onPlay;

  @override
  Widget build(BuildContext context) => OfflineLineList(
    library: AppScope.of(context).offline,
    playlist: playlist,
    playing: playing,
    status: status,
    inks: QueueRowInks.panel,
    textRight: QueueTheme.panelTextRight,
    rowKey: (cid) => ValueKey('queue-panel-row-$cid'),
    wrapRow: (index, row) => PanelReveal(order: index, child: row),
    reveal: reveal,
    onPlay: (part) => onPlay(part.episode),
    frame: (context, view) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header(QueueOrderControl(order: view.line.order, onTap: view.turnOrder, ink: QueueTheme.panelOrderInk)),
        Expanded(child: view.list(key: const ValueKey('queue-panel-list'))),
      ],
    ),
  );
}
