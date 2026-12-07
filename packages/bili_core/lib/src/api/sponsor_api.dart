import '../devlog/logger.dart';
import '../shared/clock.dart';
import 'http.dart';
import 'sponsor_models.dart';

/// 空降助手 (BilibiliSponsorBlock): the community's segments of a video and the anonymous count of skips. Nothing of
/// the account is sent.
abstract interface class SponsorApi {
  /// The segments of part [cid] of [bvid] that skip, mute or mark a point, in start order; empty when it has none.
  /// Throws when no node answers.
  Future<List<SkipSegment>> segments(String bvid, int cid);

  /// Counts one skip the player made of the segment [uuid]. Never throws: a report that fails is dropped.
  Future<void> reportViewed(String uuid);
}

/// No segments and no reports: tests, and wherever 空降助手 isn't wired.
final class NoSponsorApi implements SponsorApi {
  const NoSponsorApi();

  @override
  Future<List<SkipSegment>> segments(String bvid, int cid) async => const [];

  @override
  Future<void> reportViewed(String uuid) async {}
}

/// The public nodes over [HTTPTransport], with no cookies. A lookup sends only the first four hex digits of the BV's
/// SHA-256, so the node never learns which video is playing.
final class ClientSponsorApi implements SponsorApi {
  ClientSponsorApi(this._transport, {List<Uri>? nodes, Logger? logger, MonotonicClock? clock})
    : nodes = nodes ?? defaultNodes,
      _logger = logger ?? Logger.shared,
      _clock = clock ?? MonotonicClock.system;

  /// The revival's main node, then its official mirror.
  static final defaultNodes = [Uri.parse('https://bsb.prts.cc'), Uri.parse('https://bsb.mugendaimewtype.com')];

  final List<Uri> nodes;
  // ignore: unused_field
  final HTTPTransport _transport;
  // ignore: unused_field
  final Logger _logger;
  // ignore: unused_field
  final MonotonicClock _clock;

  @override
  Future<List<SkipSegment>> segments(String bvid, int cid) => throw UnimplementedError();

  @override
  Future<void> reportViewed(String uuid) async {}
}
