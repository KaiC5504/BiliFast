import 'package:bilifast/app/swipe_back_route.dart';
import 'package:bilifast/offline/offline_route.dart' show openOfflinePage;
import 'package:bilifast/offline/page/offline_playback.dart';
import 'package:bilifast/video/page_playback.dart' show PageSessionFactory;
import 'package:bilifast/video/page_session.dart';
import 'package:bilifast/video/player_session.dart' show Episode;
import 'package:bilifast/video/queue/play_queue.dart' show QueueOrder;
import 'package:bilifast/video/video_page.dart';
import 'package:bilifast/video/video_route.dart';
import 'package:flutter/widgets.dart';

/// An offline page's line as its playlist names and turns it: [OfflinePlaylist]'s parts under [title], 倒序 and 随机
/// turning them round, each order asked kept in [orders]. [covers] stand in for the covers saved on the phone.
class TitledLine extends ChangeNotifier implements SessionPlaylist {
  TitledLine(this.parts, this.title, {this.covers = const {}}) {
    parts.addListener(notifyListeners);
  }

  final OfflinePlaylist parts;
  final Map<int, String> covers;

  @override
  final String title;

  final orders = <QueueOrder>[];
  QueueOrder _order = QueueOrder.forward;

  @override
  List<Episode> get episodes => _order == QueueOrder.forward ? parts.episodes : parts.episodes.reversed.toList();

  @override
  String? coverFileOf(int cid) => covers[cid] ?? parts.coverFileOf(cid);

  @override
  QueueOrder get order => _order;

  @override
  void setOrder(QueueOrder order) {
    orders.add(order);
    _order = order;
    notifyListeners();
  }

  @override
  void dispose() {
    parts
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}

/// [offlinePageSession] with its playlist named [title], each made kept in [lines].
PageSessionFactory titledLineSession(
  int cid,
  String title, {
  List<TitledLine>? lines,
  Map<int, String> covers = const {},
}) =>
    ({
      required controller,
      required services,
      required open,
      required onSeeked,
      required requestLogin,
      required willPlay,
    }) {
      final line = TitledLine(
        OfflinePlaylist(services.offline, cid: cid, playing: controller),
        title,
        covers: covers,
      );
      lines?.add(line);
      return createPageSession(
        controller: controller,
        services: services,
        open: open,
        onSeeked: onSeeked,
        requestLogin: requestLogin,
        willPlay: willPlay,
        playlist: line,
      );
    };

/// Opens the offline page of [route]'s part, its line named [title], as [openOfflinePage] does.
Future<void> openTitledLine(
  NavigatorState navigator,
  VideoRoute route,
  String title, {
  List<TitledLine>? lines,
  Map<int, String> covers = const {},
}) => navigator.push(
  SwipeBackPageRoute<void>(
    builder: (_) => VideoPage(
      route: route,
      createSession: titledLineSession(route.cid!, title, lines: lines, covers: covers),
    ),
    settings: VideoRoute.pageSettings,
  ),
);
