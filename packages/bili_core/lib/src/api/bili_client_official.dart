part of 'bili_client.dart';

/// What the Android app 8.43.0 sends with every official call.
const _androidQuery = {
  'build': '8430300',
  'version': '8.43.0',
  'c_locale': 'zh_CN',
  'channel': 'master',
  'mobi_app': 'android',
  'platform': 'android',
  's_locale': 'zh_CN',
  'statistics': '{"appId":1,"platform":3,"version":"8.43.0","abtest":""}',
};

const _androidHeaders = {
  'User-Agent':
      'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/8430300 '
      'channel/master innerVer/8430300 osVer/15 network/2',
  'bili-http-engine': 'cronet',
};

const _iphoneLocale = 'zh-Hans_CN';

const _likePath = '/x/v2/view/like';
const _commentLikePath = '/x/v2/reply/action';

/// The iPhone app makes its calls through two networking stacks. These leave by the newer one: they name the phone's own
/// locale, end the User-Agent in `request_type/ktor` and carry [_newerStackHeaders]. The Android identity has no such
/// difference.
const _newerStackPaths = {'/x/v2/feed/index', _likePath, _commentLikePath, _spacePath, _spaceArchivePath};

const _newerStackHeaders = {'engine': 'ignet_http', 'Accept-Charset': 'UTF-8'};

/// What the iPhone app 9.23.1 sends with every official call (docs/reference/official-iphone-calls.md), with
/// `statistics` as its watch reports write it.
const _iphoneQuery = {
  'actionKey': 'appkey',
  'build': IphoneLabels.build,
  'c_locale': _iphoneLocale,
  'device': 'phone',
  'disable_rcmd': '0',
  'mobi_app': 'iphone',
  'platform': 'ios',
  's_locale': _iphoneLocale,
  'statistics': '{"appId":1,"version":"${IphoneLabels.version}","abtest":"","platform":1}',
};

/// `statistics` as the iPhone app's lists and taps write it, without the watch reports' `abtest`.
const _iphoneStatistics = '{"appId":1,"platform":1,"version":"${IphoneLabels.version}"}';

String _iphoneUserAgent(PhoneFacts phone, {required bool newer}) =>
    'bili-universal/${IphoneLabels.build} CFNetwork/1.0 Darwin/${phone.darwin} os/ios model/${phone.model} '
    'mobi_app/iphone build/${IphoneLabels.build} osVer/${phone.osVersion} network/2 '
    'channel/${IphoneLabels.channel}${newer ? ' request_type/ktor' : ''}';

/// The answers that mean Bilibili no longer takes the app token (账号未登录, Access Key错误).
const _rejectedTokenCodes = {-101, -2};

/// Risk control's answer over HTTP, which like its codes ([BiliRiskControlError.codes]) may be the ticket's fault and
/// never gets an automatic retry.
const _riskControlStatus = 412;

/// The HTTP answers that may be the ticket's fault, beside [_rejectedTokenCodes] and risk control's.
const _rejectedStatuses = {401, 403};

/// The official app's API, sent without the account's cookies. A call goes out as one identity, its token's (a
/// token only works with the pair that issued it) or else [BiliClient.officialIdentity]: that identity's pair signs
/// it, and its fields and headers label it. An account call ([account] true) carries the app token as `access_key`
/// and throws [BiliError.noAppToken] without one; a rejected token is reported through
/// [BiliClient.onAppTokenRejected] before the call throws. [query] and [form] win over the identity's defaults, so a
/// call can name its own `mobi_app`.
extension BiliClientOfficial on BiliClient {
  Future<T> _officialGet<T>(
    String path,
    Map<String, String> query,
    JsonDecode<T> decode, {
    String host = BiliClient.appAPI,
    bool account = true,
  }) async => _checked(await _officialCall(path, query, _officialToken(account), decode, host: host));

  /// A write; the signed fields go in the form, as the app sends them.
  Future<T> _officialPost<T>(
    String path,
    Map<String, String> form,
    JsonDecode<T> decode, {
    String host = BiliClient.appAPI,
    bool account = true,
    Map<String, String> headers = const {},
  }) async => _checked(
    await _officialCall(path, form, _officialToken(account), decode, post: true, host: host, headers: headers),
  );

  /// For writes whose success carries no data.
  Future<void> _officialPostVoid(
    String path,
    Map<String, String> form, {
    String host = BiliClient.appAPI,
    bool account = true,
    Map<String, String> headers = const {},
  }) async => _succeeded(
    await _officialCall<Object?>(
      path,
      form,
      _officialToken(account),
      (_) => null,
      post: true,
      host: host,
      headers: headers,
    ),
  );

  /// An answer whose success may carry no data.
  T? _succeeded<T>(BiliEnvelope<T> envelope) {
    if (envelope.code != 0) throw BiliError.api(code: envelope.code, message: envelope.message ?? '');
    return envelope.data;
  }

  /// Every official call: [params] signed and labelled as [token]'s identity, sent without cookies, and a rejected
  /// token reported. One refused while it carried a ticket drops the ticket and goes out once more without it, and
  /// only that answer counts; one refused by risk control only drops the ticket.
  Future<BiliEnvelope<T>> _officialCall<T>(
    String path,
    Map<String, String> params,
    AppToken? token,
    JsonDecode<T> decode, {
    bool post = false,
    String host = BiliClient.appAPI,
    Map<String, String> headers = const {},
  }) async {
    Future<BiliEnvelope<T>> send(String? ticket) {
      final fields = _officialSigned(params, token, newer: _newerStackPaths.contains(path));
      final extraHeaders = {..._officialHeaders(path, token, ticket: ticket, post: post), ...headers};
      return post
          ? _postEnvelope(path, form: fields, host: host, cookies: false, extraHeaders: extraHeaders, decode: decode)
          : _getEnvelope(
              path,
              query: fields,
              signed: false,
              host: host,
              sendCookies: false,
              extraHeaders: extraHeaders,
              decode: decode,
            );
    }

    final store = ticketStore;
    final ticket = store?.current();
    if (store != null && ticket != null) {
      try {
        final envelope = await send(ticket);
        final riskControl = BiliRiskControlError.codes.contains(envelope.code);
        if (!riskControl && !_rejectedTokenCodes.contains(envelope.code)) return envelope;
        store._refused(ticket, {'path': path, 'code': envelope.code});
        if (riskControl) return envelope;
      } on BiliHTTPError catch (error) {
        final riskControl = error.status == _riskControlStatus;
        if (!riskControl && !_rejectedStatuses.contains(error.status)) rethrow;
        store._refused(ticket, {'path': path, 'status': error.status});
        if (riskControl) rethrow;
      }
    }
    return _officialChecked(await send(null), token);
  }

  /// The headers of the identity [_officialSigned] signs the same call as; [ticket] goes with the account only beside
  /// its token.
  Map<String, String?> _officialHeaders(String path, AppToken? token, {required String? ticket, required bool post}) {
    final buvid = appBuvid;
    final newer = _newerStackPaths.contains(path);
    return switch (token?.identity ?? officialIdentity) {
      OfficialIdentity.android => {..._androidHeaders, 'buvid': ?buvid},
      OfficialIdentity.iphone => {
        'User-Agent': _iphoneUserAgent(phoneFacts, newer: newer),
        'Referer': null,
        'Accept': path == _likePath ? 'application/json' : '*/*',
        if (newer) ..._newerStackHeaders,
        if (post) 'Content-Type': 'application/x-www-form-urlencoded${newer ? '; charset=UTF-8' : ''}',
        'app-key': 'iphone',
        'env': 'prod',
        'buvid': ?buvid,
        'session_id': appSessionId,
        'x-bili-ticket': ?ticket,
        if (ticket != null && token != null) 'x-bili-mid': '${token.mid}',
      },
    };
  }

  /// The token an account call signs with, read once, so a rejection names that one even if [appToken] has changed
  /// by the time the answer comes; null for a call without the account.
  AppToken? _officialToken(bool account) {
    if (!account) return null;
    return appToken ?? (throw BiliError.noAppToken);
  }

  Map<String, String> _officialSigned(Map<String, String> params, AppToken? token, {required bool newer}) {
    final identity = token?.identity ?? officialIdentity;
    final common = switch (identity) {
      OfficialIdentity.android => _androidQuery,
      OfficialIdentity.iphone => {..._iphoneQuery, if (newer) 's_locale': '${phoneFacts.locale}'},
    };
    return identity.signer.signed({...common, ...params, 'access_key': ?token?.accessToken}, ts: _unixSeconds);
  }

  BiliEnvelope<T> _officialChecked<T>(BiliEnvelope<T> envelope, AppToken? token) {
    if (token != null && _rejectedTokenCodes.contains(envelope.code)) {
      _logger.warn(LogCategory.api, 'app token rejected', {'code': envelope.code});
      onAppTokenRejected?.call(token.accessToken);
    }
    return envelope;
  }
}
