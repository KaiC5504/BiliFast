part of 'bili_client.dart';

/// Sends what the viewer does in 推荐 as the iPhone app does, in small batches, only under an iPhone token and only
/// with its ticket. A refusal, which is any answer but [_taken], ends it until the next launch.
final class EventLog {
  /// [serial] is the first event's number, and [onSerial] hears the number a next launch may start from, ahead of any
  /// used; it throws when it can't keep it, so none is used twice. [wanted] is the viewer's own choice, read as each
  /// event comes.
  EventLog(
    this._client, {
    required this.fingerprintId,
    required this.firstLaunch,
    required int serial,
    required this._onSerial,
    required this._wanted,
  }) : _next = serial,
       _reserved = serial;

  /// From a lane's first waiting event to its send.
  static const sendAfter = Duration(seconds: 3);
  static const batchSize = 30;

  /// The most that waits on both lanes together.
  static const mostWaiting = 300;

  /// The numbers [onSerial] sets aside at once, so it isn't called with every event.
  static const serialBlock = 200;

  /// The whole answer to a batch the server took. A 200 may carry a refusal instead.
  static const _taken = 'ok';

  final BiliClient _client;

  /// The ticket's ([TicketFingerprint]).
  final String fingerprintId;

  /// The install's, the same at every launch.
  final DateTime firstLaunch;
  final void Function(int next) _onSerial;
  final bool Function() _wanted;

  final String _startSessionId = [for (var i = 0; i < 8; i++) BiliClient._random.nextInt(16).toRadixString(16)].join();

  final _realtime = _EventLane('realtime');
  final _unrealtime = _EventLane('unrealtime');
  late final _lanes = [_realtime, _unrealtime];

  int _next;

  /// The first number not set aside yet.
  int _reserved;

  /// Dropped for [mostWaiting] and not logged yet.
  int _crowdedOut = 0;

  /// Refused, out of numbers or disposed of: nothing is kept or sent again.
  bool _ended = false;

  /// Whether an event added now would be kept, so nothing is measured for a log that is off.
  bool get on {
    try {
      return !_ended && _account() != null && _wanted();
    } catch (error) {
      _client._logger.warn(LogCategory.api, 'events failed', {'error': '${error.runtimeType}'});
      return false;
    }
  }

  void add(AppEvent event) {
    if (!on) return;
    try {
      if (_next == _reserved && !_reserve()) return;
      final lane = event.kind == AppEventKind.show ? _realtime : _unrealtime;
      final numbered = NumberedEvent(event, serial: _next++, numberedAt: _client.now());
      lane.waiting.add(_WaitingEvent(numbered, _account()!.mid));
      _trim();
      // The other lane too: what it kept for want of a ticket has no timer.
      _lanes.forEach(_arm);
    } catch (error) {
      _dropped(1, 'error', error);
    }
  }

  /// False when the numbers can't be kept: the log ends, as every card would try the disk again.
  bool _reserve() {
    try {
      _onSerial(_reserved + serialBlock);
      _reserved += serialBlock;
      return true;
    } catch (error) {
      _dropped(1, 'numbers', error);
      _end('numbers');
      return false;
    }
  }

  /// Sends what waits now: the app is leaving the screen.
  Future<void> flush() => Future.wait([for (final lane in _lanes) _send(lane)]);

  void dispose() => _end('disposed');

  /// The token events are made and sent under, null when none fits.
  AppToken? _account() {
    final token = _client.appToken;
    return token?.identity == OfficialIdentity.iphone && _client.appBuvid != null ? token : null;
  }

  void _arm(_EventLane lane) {
    if (lane.waiting.isEmpty) return;
    lane.timer ??= Timer(sendAfter, () => unawaited(_send(lane)));
  }

  /// Sends what waits on [lane] now, after a send already out; what comes meanwhile has its own timer.
  Future<void> _send(_EventLane lane) {
    lane.timer?.cancel();
    lane.timer = null;
    lane.due = _next;
    return lane.sending ??= _drain(lane).then((ticketed) {
      lane.sending = null;
      if (ticketed) _arm(lane);
    });
  }

  /// False without a ticket: what waits then stays for the next event or [flush], as a timer would only find none again.
  Future<bool> _drain(_EventLane lane) async {
    try {
      while (true) {
        final token = _sift();
        final batch = lane.waiting.takeWhile((each) => each.numbered.serial < lane.due).take(batchSize).toList();
        if (token == null || batch.isEmpty) return true;
        final ticket = _client.ticketStore?.current();
        if (ticket == null) return false;
        lane.waiting.removeRange(0, batch.length);
        if (!await _deliver(lane, batch, token, ticket)) return true;
      }
    } catch (error) {
      _dropped(_clear(), 'error', error);
      return true;
    }
  }

  /// Drops what may not be sent any more, and gives the token the rest goes out under.
  AppToken? _sift() {
    if (_crowdedOut > 0) {
      _dropped(_crowdedOut, 'too many');
      _crowdedOut = 0;
    }
    if (_lanes.every((lane) => lane.waiting.isEmpty)) return null;
    if (!_wanted()) {
      _dropped(_clear(), 'switched off');
      return null;
    }
    final token = _account();
    var gone = 0;
    for (final lane in _lanes) {
      final before = lane.waiting.length;
      lane.waiting.removeWhere((each) => each.mid != token?.mid);
      gone += before - lane.waiting.length;
    }
    _dropped(gone, 'account');
    return token;
  }

  /// Whether the lane's next batch may follow.
  Future<bool> _deliver(_EventLane lane, List<_WaitingEvent> batch, AppToken token, String ticket) async {
    final sentAt = _client.now();
    final fields = {'lane': lane.name, 'count': batch.length};
    final HTTPResponse answer;
    try {
      final request = _request(lane, batch, token, ticket, sentAt);
      answer = await _client._transport.send(request);
    } catch (error) {
      _client._logger.warn(LogCategory.api, 'events failed', {
        ...fields,
        ...error is Exception
            ? BiliClient._networkFields(BiliClient._networkFailure(error))
            : {'error': '${error.runtimeType}'},
      });
      if (!_ended) _keepForOneMoreTry(lane, batch);
      return false;
    }
    if (answer.status == 200 && String.fromCharCodes(answer.body) == _taken) {
      final ms = _client.now().difference(sentAt).inMilliseconds;
      _client._logger.info(LogCategory.api, 'events sent', {...fields, 'ms': ms});
      return true;
    }
    if (!_ended) {
      _client._logger.warn(LogCategory.api, 'events refused', {
        ...fields,
        'status': answer.status,
        'bytes': answer.body.length,
      });
      _end('refused');
    }
    return false;
  }

  void _keepForOneMoreTry(_EventLane lane, List<_WaitingEvent> batch) {
    final kept = [
      for (final each in batch)
        if (!each.tried) each..tried = true,
    ];
    lane.waiting.insertAll(0, kept);
    _dropped(batch.length - kept.length, 'network');
    _trim();
  }

  HTTPRequest _request(_EventLane lane, List<_WaitingEvent> batch, AppToken token, String ticket, DateTime sentAt) {
    final path = '/log/pbmobile/${lane.name}';
    final named = {
      ..._client._officialHeaders(path, token, ticket: ticket, post: true),
      'User-Agent': _iphoneUserAgent(_client.phoneFacts, newer: true),
      ..._newerStackHeaders,
      'Accept': 'application/json',
      'Content-Type': 'application/octet-stream',
      'Content-Encoding': 'gzip',
      'neuron-events': '${batch.length}',
      'is-kmp-neuron': '1',
      'x-bili-redirect': '1',
    };
    final frame = EventFrame(
      mid: token.mid,
      buvid: _client.appBuvid!,
      fingerprintId: fingerprintId,
      firstLaunch: firstLaunch,
      sessionId: _client.appSessionId,
      startSessionId: _startSessionId,
      phone: _client.phoneFacts,
    );
    return HTTPRequest(
      url: Uri.parse('https://dataflow.biliapi.com$path?ios'),
      headers: {for (final MapEntry(:key, :value) in named.entries) key: ?value},
      method: 'POST',
      body: frame.body([for (final each in batch) each.numbered], sentAt: sentAt),
    );
  }

  /// Drops the oldest over [mostWaiting].
  void _trim() {
    while (_realtime.waiting.length + _unrealtime.waiting.length > mostWaiting) {
      final (shows, rest) = (_realtime.waiting, _unrealtime.waiting);
      final showIsOldest = rest.isEmpty || shows.isNotEmpty && shows.first.numbered.serial < rest.first.numbered.serial;
      (showIsOldest ? shows : rest).removeAt(0);
      _crowdedOut += 1;
    }
  }

  void _end(String why) {
    _ended = true;
    _dropped(_clear(), why);
  }

  /// How many waited.
  int _clear() {
    var count = _crowdedOut;
    _crowdedOut = 0;
    for (final lane in _lanes) {
      count += lane.waiting.length;
      lane.waiting.clear();
      lane.timer?.cancel();
      lane.timer = null;
    }
    return count;
  }

  /// Only [error]'s type is logged: its text could quote an event.
  void _dropped(int count, String why, [Object? error]) {
    if (count == 0) return;
    _client._logger.warn(LogCategory.api, 'events dropped', {
      'count': count,
      'why': why,
      if (error != null) 'error': '${error.runtimeType}',
    });
  }
}

final class _WaitingEvent {
  _WaitingEvent(this.numbered, this.mid);

  final NumberedEvent numbered;

  /// The account it was made under.
  final int mid;

  /// It went out once and the network failed.
  bool tried = false;
}

/// One of the two addresses events go to, each with its own timer and one send at a time.
final class _EventLane {
  _EventLane(this.name);

  final String name;
  final waiting = <_WaitingEvent>[];
  Timer? timer;
  Future<void>? sending;

  /// The send under way takes the events numbered below this.
  int due = 0;
}
