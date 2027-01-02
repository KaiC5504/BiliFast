part of 'bili_client.dart';

/// A gRPC call the server answered without a message: [status] is its `grpc-status`, null when it named none (the phone's
/// network layer may drop a trailer).
final class PhoneCallRefused implements Exception {
  const PhoneCallRefused(this.status);

  final int? status;

  @override
  String toString() => 'PhoneCallRefused($status)';
}

/// How often each of the iPhone app's own calls has failed in a row, for [BiliClientPhone].
final class _PhoneCallRecord {
  /// Failures in a row after which a call is left to the website until the next launch.
  static const most = 3;

  final _failures = <String, int>{};

  bool given(String call) => (_failures[call] ?? 0) >= most;

  void worked(String call) => _failures.remove(call);

  void failed(String call) => _failures[call] = (_failures[call] ?? 0) + 1;

  void giveUp(String call) => _failures[call] = most;
}

/// The iPhone app's gRPC calls, made only by an iPhone that holds its token and names itself ([ticketStore]), each with
/// the website's call to fall back on.
extension BiliClientPhone on BiliClient {
  /// How long an official call may take before the website is asked instead.
  static const patience = Duration(seconds: 4);

  bool get callsAsPhone =>
      opensAsPhone && appToken?.identity == OfficialIdentity.iphone && appBuvid != null && ticketStore != null;

  /// [phone]'s answer, or [web]'s where the iPhone app's calls can't be made, [name] has failed too often, or this one
  /// does. One refused by risk control is not followed by another call of any kind.
  Future<T> _phoneFirst<T>(String name, Future<T> Function() phone, Future<T> Function() web) async {
    if (!callsAsPhone || _phoneCalls.given(name)) return web();
    final watch = Stopwatch()..start();
    try {
      final answer = await phone().timeout(patience);
      _phoneCalls.worked(name);
      _logger.info(LogCategory.api, 'phone call ok', {'call': name, 'ms': watch.elapsedMilliseconds});
      return answer;
    } on BiliHTTPError catch (error) {
      _logPhoneFailure(name, watch, {'status': error.status});
      if (error.status == _riskControlStatus) {
        _phoneCalls.giveUp(name);
        rethrow;
      }
    } catch (error) {
      // Only its type: a decoding error's text can quote the answer.
      _logPhoneFailure(name, watch, switch (error) {
        PhoneCallRefused(:final status) => {'grpc': status ?? 'none'},
        _ => {'error': '${error.runtimeType}'},
      });
    }
    // Counted only once the website has answered: with no network both fail, which says nothing about the call.
    final answer = await web();
    _phoneCalls.failed(name);
    return answer;
  }

  void _logPhoneFailure(String name, Stopwatch watch, Map<String, Object> why) {
    _logger.warn(LogCategory.api, 'phone call failed', {'call': name, 'ms': watch.elapsedMilliseconds, ...why});
  }

  /// The message [method] (`bilibili.app.viewunite.v1.View/View`) answers [message] with. A refusal that may be the
  /// ticket's fault drops the ticket.
  Future<Uint8List> _phoneCall(String method, Uint8List message) async {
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
    final response = await _transport.send(
      HTTPRequest(
        url: PhoneCall.url(method),
        headers: call.headers(ticket: ticket),
        method: 'POST',
        body: GrpcFrame.encode(message),
      ),
    );
    if (response.status != 200) {
      final status = response.status;
      if (ticket != null && (_rejectedStatuses.contains(status) || status == _riskControlStatus)) {
        store._refused(ticket, {'path': method, 'status': status});
      }
      throw BiliError.http(status);
    }
    final status = response.headers['grpc-status'];
    if (response.body.isEmpty || status != null && status != '0') {
      throw PhoneCallRefused(status == null ? null : int.tryParse(status));
    }
    return GrpcFrame.decode(response.body);
  }
}
