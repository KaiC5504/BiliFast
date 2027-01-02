import 'dart:async';

import 'action_models.dart';
import 'bili_error.dart';
import 'video_models.dart';

/// What the iPhone app's one call for a video page (`View/View`) brings, which the website answers in five.
final class PhoneVideoPage {
  const PhoneVideoPage({
    required this.cid,
    required this.detail,
    required this.relation,
    required this.uploader,
    required this.tags,
    required this.related,
  });

  /// The part the answer is for, whose music is among [tags].
  final int cid;
  final VideoDetail detail;

  /// Null when the answer left out what the account did.
  final VideoRelation? relation;

  /// Null when the answer didn't say whether the account follows them.
  final UploaderCard? uploader;
  final List<VideoTag> tags;
  final List<VideoCard> related;
}

/// Who a page was asked for: the website's session and the app token, compared and never shown.
typedef PageLogin = ({String session, String accessToken});

/// The parts of the last few page answers still to be asked for, so that the page's own asks for them make no call. A
/// part is given out once, to the login it was answered for, while it is [fresh]; after a [changed] none is.
final class KeptPhonePages {
  static const most = 3;
  static const fresh = Duration(seconds: 30);

  final _kept = <KeptPhonePage>[];
  final _asks = <PhonePageAsk>[];
  var _changes = 0;

  /// A page call about to be made. Without a [login] its answer isn't kept.
  PhonePageAsk ask(int aid, {required PageLogin? login}) {
    final ask = PhonePageAsk._(this, aid, login, _changes);
    _asks.add(ask);
    return ask;
  }

  /// Completes once the call out for [aid] has answered or failed, with risk control's refusal when that is what ended
  /// it; null while none is out.
  Future<BiliRiskControlError?>? asking(int? aid) => _asks.where((ask) => ask._aid == aid).lastOrNull?._settled.future;

  KeptPhonePage? of(int? aid, {required PageLogin? login, required DateTime now}) {
    _kept.removeWhere((page) {
      final age = now.difference(page._at);
      return age.isNegative || age >= fresh;
    });
    return login == null ? null : _kept.where((page) => page._aid == aid && page._login == login).firstOrNull;
  }

  /// The account liked, followed or the like: what is kept, and any answer asked for before now, may be out of date.
  void changed() {
    _changes += 1;
    _kept.clear();
  }

  void _keep(KeptPhonePage page) {
    _kept
      ..removeWhere((kept) => kept._aid == page._aid)
      ..add(page);
    if (_kept.length > most) _kept.removeAt(0);
  }
}

/// One page call while it is out.
final class PhonePageAsk {
  PhonePageAsk._(this._pages, this._aid, this._login, this._changes);

  final KeptPhonePages _pages;
  final int _aid;
  final PageLogin? _login;
  final int _changes;
  final _settled = Completer<BiliRiskControlError?>();

  /// An answer after [settle] came too late: the website has been asked by then.
  void answered(PhoneVideoPage page, {required DateTime now}) {
    final login = _login;
    if (!_settled.isCompleted && login != null && _changes == _pages._changes) {
      _pages._keep(KeptPhonePage._(page, _aid, login, now));
    }
    settle();
  }

  /// The call is over, or given up for the website's.
  void settle([BiliRiskControlError? refusal]) {
    _pages._asks.remove(this);
    if (!_settled.isCompleted) _settled.complete(refusal);
  }
}

/// A page answer's parts, each gone once taken.
final class KeptPhonePage {
  KeptPhonePage._(PhoneVideoPage page, this._aid, this._login, this._at)
    : _cid = page.cid,
      _parts = page.detail.pages.length,
      _relation = page.relation,
      _uploader = page.uploader,
      _tags = page.tags,
      _related = page.related;

  final int _aid;
  final PageLogin _login;
  final DateTime _at;
  final int _cid;
  final int _parts;
  VideoRelation? _relation;
  UploaderCard? _uploader;
  List<VideoTag>? _tags;
  List<VideoCard>? _related;

  VideoRelation? takeRelation() {
    final relation = _relation;
    _relation = null;
    return relation;
  }

  UploaderCard? takeUploader({required int mid}) {
    final uploader = _uploader;
    if (uploader?.mid != mid) return null;
    _uploader = null;
    return uploader;
  }

  /// Another part may have music of its own.
  List<VideoTag>? takeTags({required int cid}) {
    if (cid != _cid && _parts > 1) return null;
    final tags = _tags;
    _tags = null;
    return tags;
  }

  /// Null for a page that came without any, which the website may still have.
  List<VideoCard>? takeRelated() {
    final related = _related;
    _related = null;
    return related == null || related.isEmpty ? null : related;
  }
}
