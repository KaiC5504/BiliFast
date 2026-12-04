import 'dart:async';

import 'package:bili_core/devlog.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart' show canLaunchUrl;

import '../dynamic/follow_tab/follow_parts.dart' show FollowCross;
import '../shared/theme.dart';
import 'sideload_links.dart';
import 'sideload_model.dart';
import 'sideload_section.dart';

/// Models whose banner has logged its showing: once a launch, however often 首页's list builds it again.
final _logged = Expando<bool>('expiry banner shown');

/// 首页's row over 推荐's cards while [SideloadModel.showsExpiryBanner] (ours: the official app has none): 签名今天到期
/// or 签名明天到期, 打开 SideStore when SideStore is on the phone, and a ✕. A tap on it opens SideStore; the ✕ folds it
/// away and closes it for this signature. It scrolls with the list and covers nothing. While it doesn't show it takes
/// no room at all.
class ExpiryBanner extends StatefulWidget {
  const ExpiryBanner({
    super.key,
    required this.model,
    required this.padding,
    required this.radius,
    @visibleForTesting this.openLink = launchOutside,
    @visibleForTesting this.canOpenLink = canLaunchUrl,
  });

  final SideloadModel model;

  /// The list's own room around it, folded away with it.
  final EdgeInsets padding;
  final double radius;
  final Future<bool> Function(Uri link) openLink;
  final Future<bool> Function(Uri link) canOpenLink;

  @override
  State<ExpiryBanner> createState() => _ExpiryBannerState();
}

class _ExpiryBannerState extends State<ExpiryBanner> with SingleTickerProviderStateMixin {
  late final AnimationController _fold = AnimationController(vsync: this, duration: ExpiryBannerTheme.fold, value: 1);
  late final CurvedAnimation _folding = CurvedAnimation(parent: _fold, curve: ExpiryBannerTheme.foldCurve);
  late final AppLifecycleListener _lifecycle;

  /// Whether SideStore answered as there; asked as the banner shows and again on each return to the app.
  bool _sideStore = false;
  bool _asked = false;
  bool _closing = false;
  bool _closed = false;

  SideloadModel get _model => widget.model;

  @override
  void initState() {
    super.initState();
    _model.addListener(_changed);
    // The rule moves with the clock: a return to the app reads it again, and SideStore may have come or gone.
    _lifecycle = AppLifecycleListener(onResume: _resumed);
  }

  @override
  void didUpdateWidget(ExpiryBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model == widget.model) return;
    oldWidget.model.removeListener(_changed);
    _model.addListener(_changed);
  }

  @override
  void dispose() {
    // Gone mid-fold (the list swapped for its loading cards), the ✕ still counts.
    if (_closing && !_closed) scheduleMicrotask(_model.expiryBannerClosed);
    _lifecycle.dispose();
    _model.removeListener(_changed);
    _folding.dispose();
    _fold.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _resumed() {
    if (!mounted) return;
    setState(() => _asked = false);
  }

  Future<void> _askSideStore() async {
    final there = await tryLink(sideStoreOpen, widget.canOpenLink);
    if (mounted && there != _sideStore) setState(() => _sideStore = there);
  }

  void _open() {
    if (!_sideStore || _closing) return;
    _log('opened');
    unawaited(openOrToast(context, sideStoreOpen, widget.openLink));
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _log('closed');
    if (MediaQuery.disableAnimationsOf(context)) {
      _tell();
    } else {
      unawaited(_fold.reverse().whenComplete(_tell));
    }
  }

  void _tell() {
    if (_closed) return;
    _closed = true;
    _model.expiryBannerClosed();
  }

  static void _log(String event) => Logger.shared.info(LogCategory.ui, 'sideload expiry banner', {'event': event});

  @override
  Widget build(BuildContext context) {
    if (!_model.showsExpiryBanner) return const SizedBox.shrink();
    if (!_asked) {
      _asked = true;
      unawaited(_askSideStore());
    }
    if (_logged[_model] != true) {
      _logged[_model] = true;
      _log('shown');
    }
    final title = _model.expiryBannerTitle;
    final sideStore = _sideStore;
    final style = TextStyle(fontSize: ExpiryBannerTheme.text, color: ExpiryBannerTheme.message);
    final actionStyle = style.copyWith(color: ExpiryBannerTheme.action);
    return SizeTransition(
      sizeFactor: _folding,
      alignment: Alignment.topCenter,
      child: Padding(
        padding: widget.padding,
        child: Container(
          key: const ValueKey('expiry-banner'),
          height: ExpiryBannerTheme.height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: ExpiryBannerTheme.fill,
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                button: sideStore,
                label: sideStore ? '$title，打开 SideStore' : title,
                onTap: sideStore ? _open : null,
                excludeSemantics: true,
                child: GestureDetector(
                  key: const ValueKey('expiry-banner-body'),
                  behavior: HitTestBehavior.opaque,
                  onTap: sideStore ? _open : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: ExpiryBannerTheme.inset),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style,
                            strutStyle: BiliFonts.strutOf(context, style),
                          ),
                        ),
                        if (sideStore) ...[
                          Text(
                            '打开 SideStore',
                            key: const ValueKey('expiry-banner-action'),
                            maxLines: 1,
                            style: actionStyle,
                            strutStyle: BiliFonts.strutOf(context, actionStyle),
                          ),
                          const SizedBox(width: ExpiryBannerTheme.actionGap),
                        ],
                        // The ✕'s place: its tap box draws it.
                        const SizedBox(width: ExpiryBannerTheme.cross),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: ExpiryBannerTheme.closeTarget,
                child: Semantics(
                  button: true,
                  label: '关闭',
                  onTap: _close,
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: const ValueKey('expiry-banner-close'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _close,
                    child: Padding(
                      padding: const EdgeInsets.only(right: ExpiryBannerTheme.inset),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FollowCross(
                          size: ExpiryBannerTheme.cross,
                          stroke: ExpiryBannerTheme.crossStroke,
                          color: ExpiryBannerTheme.crossInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
