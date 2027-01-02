part of 'bili_client.dart';

/// The iPhone identity's ticket: held for one account, renewed in the background as calls are made, and never waited
/// for. A call that finds none goes out without it.
final class TicketStore {
  /// [saved] is the last launch's ticket; [onChanged] hears each new one, and null when it is dropped.
  TicketStore(this._client, {required this.fingerprintId, OfficialTicket? saved, this.onChanged})
    : _ticket = saved,
      _mid = saved?.mid;

  static const renewWithin = Duration(minutes: 30);

  /// From the end of an ask to the next one, whatever came of it: a ticket shorter than [renewWithin] would otherwise
  /// be asked for again with every call.
  static const askAgainAfter = Duration(minutes: 10);

  /// From a refused ticket to the next ask: Bilibili isn't taking this phone's tickets, and the calls work without.
  static const askAgainAfterRefusal = Duration(hours: 1);

  final BiliClient _client;

  /// [TicketFingerprint]'s.
  final String fingerprintId;
  final void Function(OfficialTicket? ticket)? onChanged;

  OfficialTicket? _ticket;

  /// The account [_ticket] and the waits are for.
  int? _mid;
  DateTime? _notBefore;
  bool _asking = false;

  /// Raised when the ticket is dropped, so an answer asked for before is let go.
  int _round = 0;

  /// The ticket a call may carry now, asking for the next one when its end is near.
  String? current() {
    final token = _client.appToken;
    if (token == null || token.identity != OfficialIdentity.iphone) return null;
    if (token.mid != _mid) {
      clear();
      _mid = token.mid;
    }
    final now = _client.now();
    final ticket = _ticket;
    if (ticket == null || ticket.expiresAt.difference(now) <= renewWithin) _askUnlessWaiting(token, now);
    return ticket == null || ticket.expired(now) ? null : ticket.value;
  }

  /// The account's token is gone: its ticket goes too, with one still on its way.
  void clear() {
    final held = _ticket != null;
    _round += 1;
    _ticket = null;
    _mid = null;
    _notBefore = null;
    if (held) onChanged?.call(null);
  }

  /// A call that carried [ticket] was refused, as [refusal] says. Only the ticket still held is dropped: a call
  /// answered late may have carried the one before.
  void _refused(String ticket, Map<String, Object> refusal) {
    if (_ticket?.value != ticket) return;
    _client._logger.warn(LogCategory.api, 'ticket dropped', refusal);
    _round += 1;
    _ticket = null;
    _notBefore = _client.now().add(askAgainAfterRefusal);
    onChanged?.call(null);
  }

  void _askUnlessWaiting(AppToken token, DateTime now) {
    final buvid = _client.appBuvid;
    if (_asking || buvid == null || _waiting(now)) return;
    _asking = true;
    unawaited(_ask(token, buvid).whenComplete(() => _asking = false));
  }

  /// A wait longer than any set here means the clock was moved back since.
  bool _waiting(DateTime now) {
    final left = _notBefore?.difference(now);
    return left != null && left > Duration.zero && left <= askAgainAfterRefusal;
  }

  Future<void> _ask(AppToken token, String buvid) async {
    final round = _round;
    OfficialTicket? ticket;
    HTTPResponse? response;
    var failure = const <String, Object>{};
    try {
      final now = _client.now();
      final call = TicketCall(
        call: PhoneCall(
          token: token,
          buvid: buvid,
          fingerprintId: fingerprintId,
          sessionId: _client.appSessionId,
          phone: _client.phoneFacts,
          userAgent: _iphoneUserAgent(_client.phoneFacts, newer: false),
          offset: now.toLocal().timeZoneOffset,
        ),
        now: now,
        idfv: _client.appIdfv,
      );
      response = await _client._transport.send(
        HTTPRequest(url: TicketCall.url, headers: call.headers, method: 'POST', body: call.body),
      );
      final grpc = response.headers['grpc-status'];
      if (response.status != 200) {
        failure = {'status': response.status};
      } else if (grpc == null && response.body.isEmpty) {
        failure = {'cause': 'no status'};
      } else if (grpc != null && grpc != '0') {
        failure = {'grpc': int.tryParse(grpc) ?? 'unreadable'};
      } else {
        ticket = OfficialTicket.answered(response.body, mid: token.mid, now: _client.now());
      }
    } on TicketFailure catch (failed) {
      failure = {'cause': failed.cause};
    } catch (error) {
      // An Error too: whatever the ticket's call runs into stays out of the calls made meanwhile. Once an answer has
      // come, the error's text can quote it, so only its type is logged.
      failure = response == null && error is Exception
          ? BiliClient._networkFields(BiliClient._networkFailure(error))
          : {'error': '${error.runtimeType}'};
    }
    if (round != _round) return;
    final now = _client.now();
    _notBefore = now.add(askAgainAfter);
    if (ticket == null) {
      _client._logger.warn(LogCategory.api, 'ticket failed', failure);
      return;
    }
    _ticket = ticket;
    final hours = ticket.expiresAt.difference(now).inMinutes / 60;
    _client._logger.info(LogCategory.api, 'ticket ok', {'hours': (hours * 10).round() / 10});
    onChanged?.call(ticket);
  }
}
