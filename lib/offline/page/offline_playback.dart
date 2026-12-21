import 'dart:async';
import 'dart:math';

import 'package:bili_core/api.dart' show PlayerInfo, VideoPage, VideoView;
import 'package:bili_core/devlog.dart';
import 'package:bili_core/logic.dart' show ResumePoint;
import 'package:flutter/foundation.dart';

import '../../app/app_scope.dart';
import '../../playback/playback_controller.dart';
import '../../player/bili_player.dart';
import '../../video/page_playback.dart' show PageSessionFactory;
import '../../video/page_session.dart' show SessionOpen, createPageSession;
import '../../video/player_session.dart' show Episode, SessionLine, SessionPlaylist;
import '../../video/queue/play_queue.dart' show QueueOrder;
import '../offline_library.dart';
import '../offline_models.dart';
import '../offline_prefs.dart';
import '../pages/offline_rows.dart' show savedFile;
import '../pages/offline_shelf.dart';

/// The session of an offline page opened on part [cid]: the page's own, over the finished parts of that part's line
/// in 离线缓存 ([OfflinePlaylist]).
PageSessionFactory offlinePageSession(int cid) =>
    ({
      required PlaybackController controller,
      required AppServices services,
      required SessionOpen open,
      required void Function(double seconds) onSeeked,
      required VoidCallback requestLogin,
      required VoidCallback willPlay,
    }) => createPageSession(
      controller: controller,
      services: services,
      open: open,
      onSeeked: onSeeked,
      requestLogin: requestLogin,
      willPlay: willPlay,
      playlist: OfflinePlaylist(services.offline, cid: cid, playing: controller, prefs: services.offlinePrefs),
    );

/// What the controller plays of a finished part: the page shows the title, uploader and part it was cached with.
LocalVideo localVideoOf(OfflinePlayback playback) {
  final request = playback.item.request;
  final page = VideoPage(
    cid: request.cid,
    page: request.page,
    part: request.partTitle ?? '',
    duration: request.duration,
  );
  return LocalVideo(
    view: VideoView(
      bvid: request.bvid,
      aid: request.aid,
      title: request.title,
      owner: request.ownerName,
      pages: [page],
    ),
    page: page,
    files: playback.files,
    qualityName: playback.item.qualityName,
    danmakuFolder: playback.danmakuFolder,
    danmakuSegments: playback.danmakuSegments,
  );
}

/// Where a cached part starts: where the library saw it stop, or from 0 within 5 s of the end, as the online page
/// resumes (ResumePoint).
double offlineStart(OfflineItem? item) {
  if (item == null) return 0;
  return ResumePoint.start(
    lastPlayTimeMs: (item.position * 1000).round(),
    lastPlayCid: item.cid,
    cid: item.cid,
    duration: item.request.duration.toDouble(),
  );
}

/// Where a cached part starts for an account that may have watched it elsewhere since: Bilibili's last place in this
/// part ([ask], `/x/player/wbi/v2`), by [offlineStart]'s rule, when it answers within [wait] with a place in this part.
/// Otherwise, or while a report of this part from this phone is still [unsent] (newer than anything Bilibili has),
/// [offlineStart]'s. Logs `offline resume` in whole seconds.
Future<double> offlineResume(
  OfflineItem item, {
  required Future<PlayerInfo> Function() ask,
  required bool unsent,
  Duration wait = const Duration(seconds: 1),
  Logger? logger,
}) async {
  final local = offlineStart(item);
  double used = local;
  int? server;
  String source;
  if (unsent) {
    source = 'unsent';
  } else {
    try {
      final info = await ask().timeout(wait);
      server = info.lastPlayTimeMs ~/ 1000;
      if (info.lastPlayCid != item.cid) {
        source = 'other part';
      } else if (info.lastPlayTimeMs <= 0) {
        source = 'unwatched';
      } else {
        source = 'server';
        used = ResumePoint.start(
          lastPlayTimeMs: info.lastPlayTimeMs,
          lastPlayCid: info.lastPlayCid,
          cid: item.cid,
          duration: item.request.duration.toDouble(),
        );
      }
    } on TimeoutException {
      source = 'timeout';
    } catch (_) {
      source = 'failed';
    }
  }
  (logger ?? Logger.shared).info(LogCategory.player, 'offline resume', {
    'cid': item.cid,
    'local': local.round(),
    'server': ?server,
    'used': used.round(),
    'source': source,
  });
  return used;
}

/// An offline page's 选集, ⏭ and 自动连播: the finished parts of the line its part shows under in 离线缓存 (its 收藏夹,
/// 合集 or video, [shelfGroupOf]) in that line's order ([lineOrderOf] in [prefs], followed wherever it is turned), or
/// that part alone, so a lone video ends there. The line is part [cid]'s, the page's first; it moves only when
/// [playing] plays a cached part outside it (a row of the page's list), and keeps through a delete of the part it was
/// taken from. 随机 lasts until the order is turned again or the line moves. It notifies only when the list, its
/// line, or the line's order or title changes, not for every download's progress.
class OfflinePlaylist extends ChangeNotifier implements SessionPlaylist {
  OfflinePlaylist(this._library, {required int cid, required this._prefs, this._playing, Random? random})
    : _cid = cid,
      _group = shelfGroupOf(_library, cid),
      _random = random ?? Random() {
    _episodes = _of();
    _order = _orderNow();
    _title = _titleOf();
    _library.addListener(_changed);
    _prefs.addListener(_refresh);
    _playing?.addListener(_followPlaying);
  }

  final OfflineLibrary _library;
  final PlaybackController? _playing;
  final OfflinePrefs _prefs;
  final Random _random;

  int _cid;
  ShelfGroup? _group;

  /// The cids in 随机's order, the playing part first when it was chosen; null in the line's own order.
  List<int>? _shuffled;
  late List<Episode> _episodes;
  late QueueOrder _order;
  String _title = '';
  late final _line = _OfflineLine(this);

  @override
  List<Episode> get episodes => _episodes;

  @override
  String? coverFileOf(int cid) => savedFile(_library, _library.item(cid)?.coverFile);

  @override
  SessionLine? get line => _group == null ? null : _line;

  Future<void> _setOrder(QueueOrder order) {
    final group = _group;
    if (group == null) return Future.value();
    final saved = lineOrderFor(order);
    if (saved == null) {
      if (_shuffled != null) return Future.value();
      final rest = [
        for (final episode in _episodes)
          if (episode.cid != _cid) episode.cid,
      ]..shuffle(_random);
      _shuffled = [if (_episodes.any((episode) => episode.cid == _cid)) _cid, ...rest];
      _refresh();
      return Future.value();
    }
    _shuffled = null;
    // A refused save is logged by the prefs, which put the old order back before it throws: the list follows that.
    final save = _prefs.setLineOrder(group.key, saved);
    _refresh();
    return save;
  }

  List<OfflineItem> _parts() {
    final group = _group;
    if (group == null) {
      final alone = _library.item(_cid);
      return [if (alone != null && alone.isDone) alone];
    }
    final shuffled = _shuffled;
    if (shuffled == null) return groupParts(_library.items, group, order: lineOrderOf(_prefs, group));
    final parts = {for (final item in groupParts(_library.items, group)) item.cid: item};
    shuffled.removeWhere((cid) => !parts.containsKey(cid));
    // A part finished since goes among those still to play, never before the one playing, as PlayQueue's 随机 does.
    final known = shuffled.toSet();
    final after = shuffled.indexOf(_cid) + 1;
    for (final cid in parts.keys) {
      if (known.contains(cid)) continue;
      shuffled.insert(after + _random.nextInt(shuffled.length - after + 1), cid);
    }
    return [for (final cid in shuffled) parts[cid]!];
  }

  List<Episode> _of() {
    final group = _group;
    return [
      for (final item in _parts())
        Episode(
          bvid: item.request.bvid,
          cid: item.cid,
          title: partName(item.request, group),
          current: false,
          duration: item.request.duration > 0 ? item.request.duration : null,
        ),
    ];
  }

  QueueOrder _orderNow() {
    final group = _group;
    if (group == null) return QueueOrder.forward;
    if (_shuffled != null) return QueueOrder.shuffle;
    return lineOrderOf(_prefs, group).queue;
  }

  /// The title 已缓存视频 gives the line ([lineTitle]); kept while every part of it is gone.
  String _titleOf() {
    final group = _group;
    if (group == null) return '';
    final request = _library.items.where((item) => item.isDone && group.holds(item.request)).firstOrNull?.request;
    return request == null ? _title : lineTitle(request);
  }

  void _refresh() {
    final episodes = _of();
    final order = _orderNow();
    final title = _titleOf();
    if (listEquals(episodes, _episodes) && order == _order && title == _title) return;
    _episodes = episodes;
    _order = order;
    _title = title;
    notifyListeners();
  }

  void _changed() {
    if (_library.item(_cid)?.isDone ?? false) {
      final group = shelfGroupOf(_library, _cid);
      if (group != _group) {
        _group = group;
        _shuffled = null;
      }
    }
    _refresh();
  }

  void _followPlaying() {
    final playing = _playing;
    final cid = playing != null && playing.isLocal ? playing.page?.cid : null;
    if (cid == null || cid == _cid || !(_library.item(cid)?.isDone ?? false)) return;
    _cid = cid;
    _changed();
  }

  @override
  void dispose() {
    _library.removeListener(_changed);
    _prefs.removeListener(_refresh);
    _playing?.removeListener(_followPlaying);
    super.dispose();
  }
}

/// [OfflinePlaylist]'s line, while it has one.
final class _OfflineLine implements SessionLine {
  _OfflineLine(this._playlist);

  final OfflinePlaylist _playlist;

  @override
  String get title => _playlist._title;

  @override
  QueueOrder get order => _playlist._order;

  @override
  Future<void> setOrder(QueueOrder order) => _playlist._setOrder(order);
}

/// Keeps where a cached part stopped in the library, for its next open and 离线缓存's progress (145): every [step]
/// seconds played, on a pause, after a seek, at the end (its whole length) and when the page leaves. It belongs to the
/// open made just before it, as WatchReporter does, and tells nobody else: the page's WatchReporter tells Bilibili.
class OfflineProgress {
  OfflineProgress({required PlaybackController controller, required this._library})
    : _controller = controller,
      _open = controller.opens {
    // After the controller's own subscription, so its phase already reflects each event.
    _events = controller.player.events.listen(_onEvent);
  }

  static const step = 10.0;

  final PlaybackController _controller;
  final OfflineLibrary _library;
  final int _open;
  late final StreamSubscription<PlayerEvent> _events;

  int? _cid;
  bool _started = false;
  bool _finished = false;
  bool _left = false;
  double _saved = 0;

  /// The position at this open's last event, for a leave after a newer open has moved the controller on.
  double _position = 0;
  PlayerStatus _status = PlayerStatus.idle;

  bool get _isCurrent => _controller.opens == _open;

  void _onEvent(PlayerEvent event) {
    if (!_isCurrent || !_controller.isLocal) return;
    final cid = _controller.page?.cid;
    if (cid == null) return;
    _cid = cid;
    _position = _controller.currentSeconds;
    switch (event) {
      case StatusChanged(:final status):
        _status = status;
        // Statuses while a load starts are the player's, not the viewer's.
        if (_controller.phase != PlaybackPhase.playing) return;
        switch (status) {
          case PlayerStatus.playing when !_started:
            _started = true;
            _saved = _position;
          case PlayerStatus.playing:
            _finished = false;
          case PlayerStatus.paused when _started && !_finished:
            _save(_position);
          case PlayerStatus.ended when _started:
            _finished = true;
            _save(_length());
          default:
            break;
        }
      case PositionChanged(:final seconds):
        if (!_started || _finished || _status != PlayerStatus.playing) return;
        if ((seconds - _saved).abs() >= step) _save(seconds);
      default:
        break;
    }
  }

  /// A seek the user made on the page, kept at the position asked for.
  void seeked(double seconds) {
    if (!_isCurrent || !_started || _left) return;
    _finished = false;
    _save(seconds);
  }

  /// The page is going, or another part opens: the last position is kept.
  void leave() {
    if (_left) return;
    _left = true;
    if (_started && !_finished) _save(_isCurrent ? _controller.currentSeconds : _position);
    unawaited(_events.cancel());
  }

  double _length() {
    final player = _controller.duration.value;
    return player > 0 ? player : (_controller.page?.duration ?? 0).toDouble();
  }

  void _save(double seconds) {
    final cid = _cid;
    if (cid == null) return;
    _saved = seconds;
    _library.savePosition(cid, seconds);
  }
}
