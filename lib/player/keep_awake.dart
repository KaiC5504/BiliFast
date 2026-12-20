import 'dart:async';
import 'dart:io';

import 'package:bili_core/devlog.dart';

import 'ios/player_api.g.dart';

/// Keeps the screen on while anything holds it: a page's or a room's player that means to play, the speed test.
/// iOS has one flag for the whole app (`isIdleTimerDisabled`), so the holds are counted here: one holder letting go
/// never turns the screen's sleep back on under another.
final class KeepAwake {
  KeepAwake(this._send, {Logger? logger}) : _logger = logger ?? Logger.shared;

  factory KeepAwake.platform() => KeepAwake(Platform.isIOS ? PlayerHostApi().setKeepAwake : (_) async {});

  static KeepAwake shared = KeepAwake.platform();

  final Future<void> Function(bool on) _send;
  final Logger _logger;
  final Set<Object> _holders = {};

  bool get on => _holders.isNotEmpty;

  /// Adds or drops [holder]'s hold; the flag is sent only when [on] changes.
  void hold(Object holder, bool wanted) {
    final was = on;
    wanted ? _holders.add(holder) : _holders.remove(holder);
    if (on == was) return;
    final now = on;
    unawaited(
      Future.sync(() => _send(now)).catchError((Object error) {
        _logger.warn(LogCategory.player, 'keep awake failed', {'on': now, 'error': '$error'});
      }),
    );
  }
}
