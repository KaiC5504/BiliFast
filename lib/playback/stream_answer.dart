import 'dart:math';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/engine.dart' show PlaybackMode;

import 'codec_memory.dart';

/// A playurl answer a playback, or a video loaded ahead, goes on with.
final class StreamAnswer {
  /// [renews] is the answer it takes the place of in the same start, whose one ask of the website and one log line
  /// stand for it too.
  StreamAnswer(this.info, this.at, {StreamAnswer? renews})
    : askedWebsite = renews?.askedWebsite ?? false,
      logged = renews?.logged ?? false;

  StreamAnswer._website(this.info, this.at) : askedWebsite = true, logged = false;

  final PlayURLInfo info;

  /// When it came.
  final DateTime at;

  /// The website was asked for the list this one lacks ([StreamAnswers.goOnWith]), once whatever came.
  bool askedWebsite;

  /// Its `playurl` line is in the log.
  bool logged;

  bool get fromPhone => holdsPhoneFiles(info.dash);

  /// Whether the video is 8K by its [detail] and no stream here is: the iPhone app's call never asks for it.
  bool misses8K(VideoDetail? detail) =>
      fromPhone &&
      detail != null &&
      max(detail.width, detail.height) >= 7680 &&
      info.dash!.video.every((stream) => stream.id != StreamAnswers.id8K);

  /// Whether [dash] is the iPhone app's: one codec for each quality, where the website's has up to three.
  static bool holdsPhoneFiles(Dash? dash) => dash != null && dash.video.any((stream) => !stream.located);
}

/// Asks for a part's streams and decides whose answer it plays: the iPhone app's, or the website's where that one is of
/// no use here.
final class StreamAnswers {
  StreamAnswers({required this._client, required this._memory, required this._logger, required this._now});

  static const id8K = 127;

  final BiliClient _client;
  final CodecMemory _memory;
  final Logger _logger;
  final DateTime Function() _now;

  Future<StreamAnswer> ask({
    required String bvid,
    required int cid,
    required int quality,
    required PlaySource? source,
    StreamAnswer? renews,
  }) async {
    final info = await _client.playURL(bvid: bvid, cid: cid, quality: quality, source: source);
    return StreamAnswer(info, _now(), renews: renews);
  }

  /// What the streams of a play from [source] are asked with: null asks the website, as any play off the video page does
  /// ([PlaySource.onVideoPage]), and one the iPhone app's answer is known to be of no use to. That answer has HEVC at
  /// almost every quality, so another [codec] picked is the website's to give; direct mode can't play its files once one
  /// held hev1; or the part's own could not be prepared ([unusable]).
  PlaySource? sourceFor(
    PlaySource? source, {
    required VideoCodec codec,
    required PlaybackMode mode,
    required bool unusable,
  }) {
    if (source == null || !source.onVideoPage) return null;
    final why = unusable
        ? 'unusable'
        : phoneHEV1Out(mode)
        ? 'hev1'
        : codec != VideoCodec.hevc && !_memory.failedKinds.contains(codec.name)
        ? 'codec'
        : null;
    if (why == null) return source;
    _logger.info(LogCategory.player, 'playurl from the website', {'why': why});
    return null;
  }

  /// Whether the HEVC of the iPhone app's answers can't be played in [mode].
  bool phoneHEV1Out(PlaybackMode mode) => mode == PlaybackMode.direct && _memory.phoneFilesHoldHEV1;

  /// Why the website should be asked in place of the iPhone app's [answer]; null when that one does, or is the
  /// website's. Either its streams at [quality] are ones that can't play here (`refused`), or it leaves out the 8K that
  /// [quality] would take and [detail] says the video has (`8k`).
  String? websiteWhy(
    StreamAnswer answer, {
    required int quality,
    required Set<String> excluded,
    required bool skipHEV1,
    required bool preferHdr,
    required VideoDetail? detail,
  }) {
    final dash = answer.info.dash;
    if (dash == null || !answer.fromPhone) return null;
    DashStream? pick(Set<String> excluded, {bool skipHEV1 = false}) => chooseTracks(
      dash,
      quality: quality,
      codecOrder: const [],
      excluded: excluded,
      skipPhoneHEV1: skipHEV1,
      preferHdr: preferHdr,
    )?.video;
    final wanted = pick(excluded.intersection(const {'dolby'}));
    final playable = pick(excluded, skipHEV1: skipHEV1);
    if (playable == null || playable.id != wanted?.id) return 'refused';
    return quality >= id8K && answer.misses8K(detail) ? '8k' : null;
  }

  /// The answer to go on with: the website's when [answer] is the iPhone app's and there is a [why] to leave it, else
  /// [answer] itself, as when the website has none to give. Asked once an answer and the ones that renew it.
  Future<StreamAnswer> goOnWith(
    StreamAnswer answer, {
    required String bvid,
    required int cid,
    required int quality,
    required String? why,
  }) async {
    if (why == null || answer.askedWebsite || !answer.fromPhone) return answer;
    answer.askedWebsite = true;
    _logger.info(LogCategory.player, 'playurl from the website', {'why': why});
    try {
      final info = await _client.playURL(bvid: bvid, cid: cid, quality: quality, source: null);
      return StreamAnswer._website(info, _now());
    } catch (error) {
      _logger.warn(LogCategory.player, 'no playurl from the website', {
        'error': '${error.runtimeType}',
        'code': ?codeOf(error),
      });
      return answer;
    }
  }

  static int? codeOf(Object error) => switch (error) {
    BiliAPIError(:final code) => code,
    BiliHTTPError(:final status) => status,
    BiliRiskControlError(:final code) => code,
    _ => null,
  };
}

/// TrackSelector falls back to any codec the quality has, so rejected kinds are removed from the streams
/// first. Once anything was rejected, codecs of unknown kind are left out too. [hiRes] takes the FLAC track; without
/// [preferHdr] HDR is passed over as [TrackSelector.choose] says. [skipHEV1] leaves out the website's streams
/// labelled hev1, [skipPhoneHEV1] the HEVC of the iPhone app's answers.
TrackChoice? chooseTracks(
  Dash dash, {
  required int quality,
  required List<VideoCodec> codecOrder,
  required Set<String> excluded,
  bool skipHEV1 = false,
  bool skipPhoneHEV1 = false,
  bool hiRes = false,
  bool preferHdr = true,
}) {
  final banned = {...excluded};
  if (banned.isNotEmpty) banned.add('other');
  final videos = dash.video
      .where(
        (stream) =>
            !banned.contains(TrackSelector.codecKind(stream)) &&
            !((stream.located ? skipHEV1 : skipPhoneHEV1) && isHEV1(stream)),
      )
      .toList();
  if (videos.isEmpty) return null;
  return TrackSelector.choose(
    Dash(duration: dash.duration, video: videos, audio: dash.audio, flac: dash.flac),
    quality: quality,
    codecOrder: codecOrder.where((codec) => !banned.contains(codec.name)).toList(),
    hiRes: hiRes,
    preferHdr: preferHdr,
  );
}

bool isHEV1(DashStream stream) => stream.codecs.startsWith('hev1');
