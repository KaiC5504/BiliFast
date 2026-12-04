import 'dart:io' show Platform;

import 'package:bili_core/devlog.dart';
import 'package:flutter/foundation.dart';

import 'playback_controller.dart';

/// What the phone's measuring runs vary in a switch across the cap, and whether the controller traces its decisions.
/// The UI test launches the app with these in its environment; without them, the defaults are the app's own.
@immutable
final class PlaybackTuning {
  const PlaybackTuning({
    this.trace = false,
    this.hold = true,
    this.fileStepLeadSeconds = PlaybackController.fileStepLeadSeconds,
    this.playlistsStepLeadSeconds = PlaybackController.playlistsStepLeadSeconds,
    this.stepReadySeconds = PlaybackController.stepReadySeconds,
  });

  /// `BILIFAST_TRACE=1`: one `trace decision` line per decision around rates and steps.
  final bool trace;

  /// `BILIFAST_HOLD`, `1` or `0`: a pick up across the cap with its step ready keeps the rate playing until the
  /// hand-over; without it, 2.0 goes in place at once.
  final bool hold;

  /// `BILIFAST_STEP_LEAD_FILE`, wall seconds.
  final double fileStepLeadSeconds;

  /// `BILIFAST_STEP_LEAD_PLAYLIST`, wall seconds.
  final double playlistsStepLeadSeconds;

  /// `BILIFAST_STEP_READY`, wall seconds.
  final double stepReadySeconds;

  /// Names this reads; a value it can't take keeps the default.
  static const traceName = 'BILIFAST_TRACE';
  static const holdName = 'BILIFAST_HOLD';
  static const fileLeadName = 'BILIFAST_STEP_LEAD_FILE';
  static const playlistLeadName = 'BILIFAST_STEP_LEAD_PLAYLIST';
  static const readyName = 'BILIFAST_STEP_READY';

  factory PlaybackTuning.fromEnvironment([Map<String, String>? environment]) {
    final values = environment ?? Platform.environment;
    const defaults = PlaybackTuning();
    double seconds(String name, double fallback) {
      final value = double.tryParse(values[name]?.trim() ?? '');
      return value != null && value.isFinite && value >= 0 ? value : fallback;
    }

    return PlaybackTuning(
      trace: values[traceName]?.trim() == '1',
      hold: switch (values[holdName]?.trim()) {
        '0' => false,
        _ => true,
      },
      fileStepLeadSeconds: seconds(fileLeadName, defaults.fileStepLeadSeconds),
      playlistsStepLeadSeconds: seconds(playlistLeadName, defaults.playlistsStepLeadSeconds),
      stepReadySeconds: seconds(readyName, defaults.stepReadySeconds),
    );
  }

  /// The process's own, read once a launch and logged as it is read.
  static final PlaybackTuning launch = PlaybackTuning.fromEnvironment()..logVariants(Logger.shared);

  bool get _isDefault => this == const PlaybackTuning();

  /// One `trace variants` line, only when the trace is on or a variant differs from the app's own: a normal launch
  /// logs nothing.
  void logVariants(Logger logger) {
    if (_isDefault) return;
    logger.info(LogCategory.player, 'trace variants', {
      'trace': trace,
      'hold': hold ? 1 : 0,
      'leadFile': fileStepLeadSeconds,
      'leadPlaylist': playlistsStepLeadSeconds,
      'ready': stepReadySeconds,
    });
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackTuning &&
      other.trace == trace &&
      other.hold == hold &&
      other.fileStepLeadSeconds == fileStepLeadSeconds &&
      other.playlistsStepLeadSeconds == playlistsStepLeadSeconds &&
      other.stepReadySeconds == stepReadySeconds;

  @override
  int get hashCode => Object.hash(trace, hold, fileStepLeadSeconds, playlistsStepLeadSeconds, stepReadySeconds);
}
