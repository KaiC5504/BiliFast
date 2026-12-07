import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../devlog/log_event.dart';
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

/// No 空降助手 node answered a lookup.
final class SponsorUnavailable implements Exception {
  const SponsorUnavailable();

  @override
  String toString() => 'SponsorUnavailable: no node answered';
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

  static const _lookupTimeout = Duration(seconds: 6);
  static const _reportTimeout = Duration(seconds: 15);
  static const _cacheMs = 60 * 60 * 1000;
  static const _cacheLimit = 256;
  static const _backoffFirstMs = 15 * 60 * 1000;
  static const _backoffMaxMs = 24 * 60 * 60 * 1000;

  // The server answers only the sponsor category unless asked for the rest.
  static final _lookupQuery = {
    'categories': jsonEncode([for (final category in SponsorCategory.values) category.key]),
    'actionTypes': jsonEncode([for (final action in SponsorAction.values) action.key]),
  };

  final List<Uri> nodes;
  final HTTPTransport _transport;
  final Logger _logger;
  final MonotonicClock _clock;

  final Map<String, _Answer> _cache = {};
  final Map<String, Future<_Answer>> _inFlight = {};
  final Map<Uri, _Standing> _standing = {};

  @override
  Future<List<SkipSegment>> segments(String bvid, int cid) async {
    final prefix = sha256.convert(utf8.encode(bvid)).toString().substring(0, 4);
    final cached = _fresh(prefix);
    final answer = cached ?? await (_inFlight[prefix] ??= _shared(prefix));
    final kept = [
      for (final segment in answer.videos[bvid] ?? const <SkipSegment>[])
        if (segment.cid == cid) segment,
    ]..sort(_byStart);
    _logger.info(LogCategory.api, 'sponsor segments', {
      'kept': kept.length,
      'node': answer.host,
      'cached': cached != null,
    });
    return kept;
  }

  @override
  Future<void> reportViewed(String uuid) async {
    final order = _order();
    if (order.isEmpty) return;
    final node = order.first;
    final url = _endpoint(node, '/api/viewedVideoSponsorTime', {'UUID': uuid});
    try {
      final response = await _transport.send(HTTPRequest(url: url, method: 'POST', timeout: _reportTimeout));
      if (response.status < 200 || response.status > 299) {
        _logger.warn(LogCategory.api, 'sponsor view report failed', {'node': node.host, 'status': response.status});
      }
    } on Object catch (error) {
      _logger.warn(LogCategory.api, 'sponsor view report failed', {'node': node.host, 'error': _errorKind(error)});
    }
  }

  _Answer? _fresh(String prefix) {
    final answer = _cache[prefix];
    if (answer == null) return null;
    if (_clock.nowMs() - answer.atMs < _cacheMs) return answer;
    _cache.remove(prefix);
    return null;
  }

  Future<_Answer> _shared(String prefix) => _fetch(prefix).whenComplete(() {
    // A block body: handed the removed future, which is this one, whenComplete would wait on itself.
    _inFlight.remove(prefix);
  });

  Future<_Answer> _fetch(String prefix) async {
    for (final node in _order()) {
      final videos = await _ask(node, prefix);
      if (videos == null) continue;
      final answer = _Answer(videos, node.host, _clock.nowMs());
      _remember(prefix, answer);
      return answer;
    }
    throw const SponsorUnavailable();
  }

  /// The node's videos under [prefix] by BV, or null when it failed.
  Future<Map<String, List<SkipSegment>>?> _ask(Uri node, String prefix) async {
    final url = _endpoint(node, '/api/skipSegments/$prefix', _lookupQuery);
    final HTTPResponse response;
    try {
      response = await _transport.send(HTTPRequest(url: url, timeout: _lookupTimeout));
    } on Object catch (error) {
      _failed(node, {'error': _errorKind(error)});
      return null;
    }
    // Older servers answer 404 for a prefix with no segments.
    if (response.status == 404) {
      _standing.remove(node);
      return const {};
    }
    if (response.status != 200) {
      _failed(node, {'status': response.status});
      return null;
    }
    final videos = _decode(response.body);
    if (videos == null) {
      _failed(node, {'status': response.status, 'error': 'body'});
      return null;
    }
    _standing.remove(node);
    return videos;
  }

  /// The nodes to try in order: those not backing off, or else the one whose backoff ends soonest.
  List<Uri> _order() {
    if (nodes.isEmpty) return const [];
    final now = _clock.nowMs();
    final ready = [
      for (final node in nodes)
        if ((_standing[node]?.untilMs ?? 0) <= now) node,
    ];
    if (ready.isNotEmpty) return ready;
    return [nodes.reduce((best, node) => _standing[node]!.untilMs < _standing[best]!.untilMs ? node : best)];
  }

  void _failed(Uri node, Map<String, Object> fields) {
    final standing = _standing.putIfAbsent(node, _Standing.new)..failures += 1;
    final backoff = math.min(_backoffFirstMs * math.pow(2, math.min(standing.failures - 1, 16)), _backoffMaxMs);
    standing.untilMs = _clock.nowMs() + backoff;
    _logger.warn(LogCategory.api, 'sponsor node failed', {'node': node.host, ...fields});
  }

  void _remember(String prefix, _Answer answer) {
    _cache.removeWhere((_, cached) => answer.atMs - cached.atMs >= _cacheMs);
    _cache.remove(prefix);
    if (_cache.length >= _cacheLimit) _cache.remove(_cache.keys.first);
    _cache[prefix] = answer;
  }

  static Uri _endpoint(Uri node, String path, Map<String, String> query) {
    final base = node.path.endsWith('/') ? node.path.substring(0, node.path.length - 1) : node.path;
    return node.replace(path: '$base$path', queryParameters: query);
  }

  static String _errorKind(Object error) => error is TimeoutException ? 'timeout' : error.runtimeType.toString();

  static int _byStart(SkipSegment a, SkipSegment b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : a.end.compareTo(b.end);
  }

  /// Null when the body isn't a JSON array; an entry or segment that doesn't parse is skipped.
  static Map<String, List<SkipSegment>>? _decode(Uint8List body) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(body));
    } on FormatException {
      return null;
    }
    if (json is! List<Object?>) return null;
    final videos = <String, List<SkipSegment>>{};
    for (final entry in json) {
      if (entry is! Map<String, Object?>) continue;
      final bvid = entry['videoID'];
      final segments = entry['segments'];
      if (bvid is! String || segments is! List<Object?>) continue;
      final kept = videos.putIfAbsent(bvid, () => []);
      for (final raw in segments) {
        final segment = _segment(raw);
        if (segment != null) kept.add(segment);
      }
    }
    return videos;
  }

  static SkipSegment? _segment(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    final cid = switch (raw['cid']) {
      final int value => value,
      final String value => int.tryParse(value),
      _ => null,
    };
    final category = switch (raw['category']) {
      final String key => SponsorCategory.byKey(key),
      _ => null,
    };
    // `full` (a whole-video label) and any unknown action come back null and are dropped.
    final action = switch (raw['actionType']) {
      final String key => SponsorAction.byKey(key),
      _ => null,
    };
    final uuid = raw['UUID'];
    final span = raw['segment'];
    if (cid == null || category == null || action == null || uuid is! String || uuid.isEmpty) return null;
    if (span is! List<Object?> || span.length < 2) return null;
    final start = _seconds(span[0]);
    final end = action == SponsorAction.poi ? start : _seconds(span[1]);
    if (start == null || end == null || start < 0 || end < start) return null;
    final duration = _seconds(raw['videoDuration']);
    return SkipSegment(
      uuid: uuid,
      cid: cid,
      category: category,
      action: action,
      start: start,
      end: end,
      videoDuration: duration != null && duration > 0 ? duration : null,
    );
  }

  static double? _seconds(Object? value) => value is num && value.isFinite ? value.toDouble() : null;
}

final class _Answer {
  _Answer(this.videos, this.host, this.atMs);

  final Map<String, List<SkipSegment>> videos;
  final String host;
  final double atMs;
}

final class _Standing {
  int failures = 0;
  double untilMs = 0;
}
