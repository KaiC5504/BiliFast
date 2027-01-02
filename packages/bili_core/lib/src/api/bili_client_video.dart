part of 'bili_client.dart';

/// Ads and game cards in the related list carry a `redirect_url` instead of a playable video.
VideoCard? _relatedItem(Object? json) {
  final redirect = JsonObject.from(json).string('redirect_url') ?? '';
  return redirect.isEmpty ? attempt(() => VideoCard.fromJson(json)) : null;
}

/// A video's related list. The iPhone app's has about ten [cards]; only the website's is [whole], about forty.
typedef RelatedVideos = ({List<VideoCard> cards, bool whole});

extension BiliClientVideo on BiliClient {
  /// One of [bvid] or [aid]. With a [source] the iPhone app's call is tried first, as in [BiliClient.playURL].
  Future<VideoDetail> videoDetail({String? bvid, int? aid, required PlaySource? source}) {
    if ((bvid == null) == (aid == null)) throw ArgumentError('videoDetail needs exactly one of bvid and aid');
    final query = bvid != null ? {'bvid': bvid} : {'aid': '$aid'};
    Future<VideoDetail> web() =>
        get('/x/web-interface/wbi/view', query: query, signed: true, decode: VideoDetail.fromJson);
    final id = aid ?? bvToAv(bvid!);
    return source == null || id == null ? web() : _phoneDetail(id, source: source, web: web);
  }

  /// The detail of the iPhone app's page call, whose other parts are kept for the asks that follow ([_keptPage]).
  Future<VideoDetail> _phoneDetail(
    int aid, {
    required PlaySource source,
    required Future<VideoDetail> Function() web,
  }) async {
    final ask = _phonePages.ask(aid, login: _pageLogin);
    try {
      final detail = await _phoneFirst<VideoDetail?>(
        'view',
        () async {
          try {
            final page = await phoneVideoPage(aid: aid, source: source);
            ask.answered(page, now: now());
            return page.detail;
          } on LeftToWebsite catch (left) {
            // The call itself worked, so this is no failure of it.
            _logger.info(LogCategory.api, 'phone page left to the website', {'why': left.why});
            return null;
          }
        },
        () {
          ask.settle();
          return web();
        },
      );
      if (detail != null) return detail;
      ask.settle();
      return await web();
    } finally {
      ask.settle();
    }
  }

  /// Null unless the website's login and the app token are both held and name the same account.
  PageLogin? get _pageLogin {
    final (session, token) = (cookies.value('SESSDATA'), appToken);
    if (session == null || session.isEmpty || token == null) return null;
    final mid = cookies.value('DedeUserID');
    return mid == null || mid == '${token.mid}' ? (session: session, accessToken: token.accessToken) : null;
  }

  KeptPhonePage? _keptPage(int? aid) => _phonePages.of(aid, login: _pageLogin, now: now());

  Future<PlayerInfo> playerInfo({required String bvid, required int cid}) =>
      get('/x/player/wbi/v2', query: {'bvid': bvid, 'cid': '$cid'}, signed: true, decode: PlayerInfo.fromJson);

  /// The seek preview's frames for one part.
  Future<VideoShot> videoShot({required String bvid, required int cid}) => get(
    '/x/player/videoshot',
    query: {'bvid': bvid, 'cid': '$cid', 'index': '1'},
    signed: false,
    decode: VideoShot.fromJson,
  );

  /// The server's display string ("1.2万+"), not a number.
  Future<String> onlineCount({required int aid, required String bvid, required int cid}) => _phoneFirst(
    'online',
    () => phoneOnlineCount(aid: aid, cid: cid),
    () => get(
      '/x/player/online/total',
      query: {'aid': '$aid', 'bvid': bvid, 'cid': '$cid'},
      signed: false,
      decode: (json) => JsonObject.from(json).string('total') ?? '',
    ),
  );

  Future<List<VideoCard>> related({required String bvid}) async => (await relatedVideos(bvid: bvid)).cards;

  /// The page asks beside its video's own call, so while the iPhone app's is out this waits for it.
  Future<RelatedVideos> relatedVideos({required String bvid}) async {
    final aid = bvToAv(bvid);
    if (_phonePages.asking(aid) case final out?) await out;
    if (_keptPage(aid)?.takeRelated() case final kept?) return (cards: kept, whole: false);
    return (cards: await websiteRelated(bvid: bvid), whole: true);
  }

  Future<List<VideoCard>> websiteRelated({required String bvid}) async {
    final cards = await _getIfPresent(
      '/x/web-interface/archive/related',
      query: {'bvid': bvid},
      signed: false,
      decode: (json) => [for (final card in lossy(_array(json), _relatedItem)) ?card],
    );
    return cards ?? [];
  }

  Future<void> heartbeat({required String bvid, required int cid, required int playedTime}) => postVoid(
    '/x/click-interface/web/heartbeat',
    form: {'bvid': bvid, 'cid': '$cid', 'type': '3', 'played_time': '$playedTime'},
    referer: 'https://www.bilibili.com/video/$bvid',
  );

  Future<void> addToWatchLater({required int aid}) => postVoid('/x/v2/history/toview/add', form: {'aid': '$aid'});
}
