part of 'bili_client.dart';

/// A gRPC call the server answered without a message: [status] is its `grpc-status`, null when it named none (the phone's
/// network layer may drop a trailer), and [code] Bilibili's own where it gave one.
final class PhoneCallRefused implements Exception {
  const PhoneCallRefused(this.status, {this.code});

  final int? status;
  final int? code;

  @override
  String toString() => 'PhoneCallRefused($status, $code)';
}

/// One of the iPhone app's calls while it is out. [silences] is how many silences were known as it left: a later one is
/// the silence it may itself run into.
final class _PhoneAttempt {
  const _PhoneAttempt(this.call, this.silences);

  final String call;
  final int silences;
}

/// Which of the iPhone app's own calls may still be made, for [BiliClientPhone].
final class _PhoneCallRecord {
  /// Failures in a row after which a call is left to the website until the next launch, and timeouts in a row after
  /// which every one is.
  static const most = 3;

  /// How long the website alone is asked after a server that didn't answer.
  static const rest = Duration(minutes: 1);

  final _failures = <String, int>{};
  bool _allGivenUp = false;
  int _timeouts = 0;
  int _silences = 0;
  DateTime? _restsUntil;

  /// Risk control's first refusal. A call still out when it comes isn't passed on to the website.
  BiliRiskControlError? refusal;

  /// The one call let out after a rest, while the others still wait for what it finds.
  _PhoneAttempt? _trial;

  /// Null when the website is to be asked instead. What it returns is given back to [over].
  _PhoneAttempt? start(String call, DateTime now) {
    if (_allGivenUp || (_failures[call] ?? 0) >= most) return null;
    final attempt = _PhoneAttempt(call, _silences);
    final left = _restsUntil?.difference(now);
    if (left == null) return attempt;
    // A rest longer than any set here means the clock was moved back since.
    if (_trial != null || left > Duration.zero && left <= rest) return null;
    return _trial = attempt;
  }

  void over(_PhoneAttempt attempt) {
    if (identical(_trial, attempt)) _trial = null;
  }

  /// For a tap that timed out or got an unclear answer, which nobody repeats: the next one is the website's.
  void leave(String call) => _failures[call] = most;

  /// The server answered, whatever it said.
  void heard(_PhoneAttempt attempt) {
    _timeouts = 0;
    if (identical(_trial, attempt)) _restsUntil = null;
  }

  void worked(_PhoneAttempt attempt) {
    heard(attempt);
    _failures.remove(attempt.call);
  }

  /// Whether this is the failure that gives the call up.
  bool failed(_PhoneAttempt attempt) {
    final failures = _failures[attempt.call] = (_failures[attempt.call] ?? 0) + 1;
    return failures == most && !_allGivenUp;
  }

  /// The server didn't answer [attempt], [timedOut] or not reached at all; whether this gives every call up. Calls that
  /// were out together ran into one silence, which counts once.
  bool silent(_PhoneAttempt attempt, DateTime now, {required bool timedOut}) {
    if (attempt.silences != _silences) return false;
    _silences += 1;
    _restsUntil = now.add(rest);
    if (timedOut) _timeouts += 1;
    return _timeouts >= most && giveUpAll();
  }

  /// Whether they weren't given up already.
  bool giveUpAll() {
    final first = !_allGivenUp;
    _allGivenUp = true;
    return first;
  }
}

/// The iPhone app's own calls, made only by an iPhone or iPad that holds its token and names itself ([ticketStore]),
/// each with the website's call to fall back on.
extension BiliClientPhone on BiliClient {
  /// How long an official call may take before the website is asked instead.
  static const patience = Duration(seconds: 4);

  /// The cookies and the token can name two accounts while a login is being changed; the website's call, made with the
  /// cookies, is then the one that answers for who is logged in.
  bool get callsAsPhone {
    final token = appToken;
    if (!opensAsPhone || token == null || appBuvid == null || ticketStore == null) return false;
    final mid = cookies.value('DedeUserID');
    return token.identity == OfficialIdentity.iphone && (mid == null || mid == '${token.mid}');
  }

  /// [phone]'s answer, or [web]'s where the iPhone app's calls can't be made, [_phoneCalls] holds this one back, or it
  /// fails or leaves the video to the website. One refused by risk control throws [BiliRiskControlError] without
  /// asking [web], as does one out beside it that fails or leaves the video to the website after the refusal, and no
  /// official call is made again until the next launch.
  Future<T> _phoneFirst<T>(String name, Future<T> Function() phone, Future<T> Function() web) async {
    final attempt = callsAsPhone ? _phoneCalls.start(name, now()) : null;
    if (attempt == null) return web();
    final watch = Stopwatch()..start();
    try {
      final Object failure;
      try {
        final answer = await phone().timeout(patience);
        _phoneCalls.worked(attempt);
        _logger.info(LogCategory.api, 'phone call ok', {'call': name, 'ms': watch.elapsedMilliseconds});
        return answer;
      } on LeftToWebsite catch (left) {
        _phoneCalls.worked(attempt);
        _logger.info(LogCategory.api, 'phone call left to the website', {
          'call': name,
          'ms': watch.elapsedMilliseconds,
          'why': left.why,
        });
        _stopIfRefused();
        return await web();
      } catch (error) {
        _logger.warn(LogCategory.api, 'phone call failed', {
          'call': name,
          'ms': watch.elapsedMilliseconds,
          ..._phoneFailure(error),
        });
        if (error is BiliRiskControlError) rethrow;
        failure = error;
      }
      _stopIfRefused();
      return await _webInstead(attempt, failure, web);
    } finally {
      _phoneCalls.over(attempt);
    }
  }

  /// A tap by [phone], the iPhone app's own call, or by [web] where that can't be made or the server refused it. One
  /// whose answer doesn't say so may have been done: it throws, and nothing is asked in its place.
  Future<void> _phoneWrite(String name, Future<void> Function() phone, Future<void> Function() web) async {
    final attempt = callsAsPhone ? _phoneCalls.start(name, now()) : null;
    if (attempt == null) return web();
    final watch = Stopwatch()..start();
    try {
      await phone();
      _phoneCalls.worked(attempt);
      _logger.info(LogCategory.api, 'phone call ok', {'call': name, 'ms': watch.elapsedMilliseconds});
    } catch (error) {
      _logger.warn(LogCategory.api, 'phone call failed', {
        'call': name,
        'ms': watch.elapsedMilliseconds,
        ..._phoneFailure(error),
      });
      if (!_refusedTap(error)) {
        final timedOut = _timedOut(error);
        // A lost connection says nothing about the call, and risk control has ended them all already.
        if (timedOut || error is! BiliNetworkError && error is! BiliRiskControlError) {
          _phoneCalls.leave(name);
          _logGivenUp(name, timedOut ? 'timeout' : 'unclear answer');
        }
        rethrow;
      }
      _stopIfRefused();
      await _webInstead(attempt, error, web);
    } finally {
      _phoneCalls.over(attempt);
    }
  }

  /// The transport's own timeout, or NSURLErrorTimedOut.
  static bool _timedOut(Object error) =>
      error is BiliNetworkError && (error.type == 'TimeoutException' || error.code == -1001);

  /// Whether [error] says that a tap was not done. A server's own fault or an answer that can't be read doesn't.
  static bool _refusedTap(Object error) => switch (error) {
    BiliHTTPError(:final status) => status >= 400 && status < 500,
    BiliAPIError(:final code) || PhoneCallRefused(:final int code) => !_serverFault(code),
    // Cancelled, unknown, deadline exceeded, aborted, internal, unavailable and data loss leave it open.
    PhoneCallRefused(:final int status) =>
      !const {0, 1, 2, 4, 10, 13, 14, 15}.contains(status) && !_serverFault(status),
    BiliNoAppTokenError() => true,
    _ => false,
  };

  /// Bilibili's codes for its own faults.
  static bool _serverFault(int code) => code <= -500 && code >= -599;

  /// [call], one of the app's REST calls: risk control's refusal ends every call of the iPhone app's, as [_phoneCall]'s
  /// does.
  Future<T> _phoneRest<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on BiliError catch (error) {
      if (!error.isRiskControl) rethrow;
      final refusal = switch (error) {
        BiliRiskControlError() => error,
        BiliAPIError(:final code) => BiliRiskControlError(code),
        _ => const BiliRiskControlError(_riskControlStatus),
      };
      _endedBy(refusal);
      throw refusal;
    }
  }

  void _endedBy(BiliRiskControlError refusal) {
    _phoneCalls.refusal ??= refusal;
    if (_phoneCalls.giveUpAll()) _logGivenUp('all', 'risk control');
  }

  /// [_phoneFirst] for the video [aid] opened from [source]; [web]'s alone when either isn't known. The official app
  /// asks for a page and its streams only on the video page, and for danmaku [onAnyPage].
  Future<T> _phoneFirstFrom<T>(
    String name,
    PlaySource? source,
    int? aid,
    Future<T> Function(int aid, PlaySource source) phone,
    Future<T> Function() web, {
    bool onAnyPage = false,
  }) {
    if (source == null || aid == null || !(onAnyPage || source.onVideoPage)) return web();
    return _phoneFirst(name, () => phone(aid, source), web);
  }

  /// For a call that was out: none goes out once one was refused, so the refusal came meanwhile.
  void _stopIfRefused() {
    if (_phoneCalls.refusal case final refusal?) throw refusal;
  }

  /// [web]'s answer after [failure], which is counted only once the website has answered: with no network both fail, which
  /// says nothing about the call.
  Future<T> _webInstead<T>(_PhoneAttempt attempt, Object failure, Future<T> Function() web) async {
    final timedOut = failure is TimeoutException;
    final silent = timedOut || failure is BiliNetworkError;
    if (!silent) _phoneCalls.heard(attempt);
    void noteSilence() {
      if (silent && _phoneCalls.silent(attempt, now(), timedOut: timedOut)) _logGivenUp('all', 'timeouts');
    }

    final T answer;
    try {
      answer = await web();
    } on BiliError catch (error) {
      // A refusal is an answer too: the network is there.
      if (error is! BiliNetworkError) noteSilence();
      rethrow;
    }
    noteSilence();
    if (_phoneCalls.failed(attempt)) _logGivenUp(attempt.call, 'failures');
    return answer;
  }

  void _logGivenUp(String call, String why) =>
      _logger.warn(LogCategory.api, 'phone call given up', {'call': call, 'why': why});

  /// What the log may say of [error]: its type, its numbers and the words this app wrote itself. Any other error's text
  /// can quote the answer.
  static Map<String, Object> _phoneFailure(Object error) => switch (error) {
    BiliRiskControlError() => _riskFields(error),
    BiliHTTPError(:final status) => {'status': status},
    BiliAPIError(:final code) => {'code': code},
    PhoneCallRefused(:final status, :final code) => {'grpc': status ?? 'none', 'code': ?code},
    BiliNetworkError() => BiliClient._networkFields(error),
    DecodeError(message: final why) ||
    BiliDecodingError(detail: final why) ||
    TicketFailure(cause: final why) => {'error': '${error.runtimeType}', 'why': why},
    _ => {'error': '${error.runtimeType}'},
  };

  static Map<String, Object> _riskFields(BiliRiskControlError refusal) => {
    refusal.code == _riskControlStatus ? 'status' : 'code': refusal.code,
  };

  /// What [read] makes of the message [method] (`bilibili.app.viewunite.v1.View/View`) answers [message] with. A refusal
  /// that may be the ticket's fault drops the ticket, and risk control's, which [read] may be the one to find, gives up
  /// every call of the iPhone app's, even when it comes too late for the one who asked.
  Future<T> _phoneCall<T>(String method, Uint8List message, T Function(Uint8List answer) read) async {
    final (token, buvid, store) = (appToken, appBuvid, ticketStore);
    if (token == null || buvid == null || store == null) throw BiliError.noAppToken;
    final ticket = store.current();
    final call = PhoneCall(
      token: token,
      buvid: buvid,
      fingerprintId: store.fingerprintId,
      sessionId: appSessionId,
      phone: phoneFacts,
      userAgent: _iphoneUserAgent(phoneFacts, newer: false),
      offset: now().toLocal().timeZoneOffset,
    );
    final request = HTTPRequest(
      url: PhoneCall.url(method),
      headers: call.headers(ticket: ticket),
      method: 'POST',
      body: GrpcFrame.encode(message),
    );
    final HTTPResponse response;
    try {
      response = await _transport.send(request);
    } on BiliError {
      rethrow;
    } on Exception catch (error, stack) {
      Error.throwWithStackTrace(BiliClient._networkFailure(error), stack);
    }
    try {
      return read(_phoneMessage(response));
    } on BiliRiskControlError catch (refusal) {
      if (ticket != null) store._refused(ticket, {'path': method, ..._riskFields(refusal)});
      _endedBy(refusal);
      rethrow;
    } on BiliHTTPError catch (error) {
      if (ticket != null && _rejectedStatuses.contains(error.status)) {
        store._refused(ticket, {'path': method, 'status': error.status});
      }
      rethrow;
    }
  }

  static Uint8List _phoneMessage(HTTPResponse response) {
    final HTTPResponse(:status, :headers, :body) = response;
    if (status == _riskControlStatus) throw const BiliError.riskControl(_riskControlStatus);
    final grpc = headers['grpc-status'];
    final refused = grpc == null ? status != 200 || body.isEmpty : grpc != '0';
    if (refused) {
      if (GrpcRefusal.riskControl(headers) case final code?) throw BiliError.riskControl(code);
    }
    if (status != 200) throw BiliError.http(status);
    if (refused || body.isEmpty) {
      throw PhoneCallRefused(grpc == null ? null : int.tryParse(grpc), code: GrpcRefusal.code(headers));
    }
    return GrpcFrame.decode(body);
  }
}
