import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/logic.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../app/form_factor.dart';
import '../app/zoom_back_route.dart';
import '../shared/cover_placeholder.dart';
import '../shared/cover_preset.dart';
import '../shared/remote_image.dart';
import '../shared/theme.dart';
import '../space/uploader_tap.dart';
import '../video/video_route.dart';
import 'feed_dislike.dart';
import 'feed_model.dart' show CardDislike;
import 'feed_more_sheet.dart';

/// Card sizes that depend on the text size, so the grid can give every card the same height.
abstract final class FeedCardSize {
  static double titleHeight(TextScaler scaler, {bool pad = false}) {
    final look = _CardLook.of(pad);
    return scaler.scale(look.titleText) * look.titleHeight * 2;
  }

  /// The tag, uploader and ⋮ row with its gaps. Its text keeps one size.
  static const footerHeight = BiliMetrics.cardFooterInset * 2 + BiliMetrics.cardTagHeight;

  /// The whole card for a column [width] wide: the cover, two title lines, the footer and their gaps.
  static double height(double width, TextScaler scaler, {bool pad = false}) {
    final look = _CardLook.of(pad);
    return width / look.coverAspect + look.titleTop + titleHeight(scaler, pad: pad) + look.footer;
  }

  /// The cover's box on a card [width] wide: what its picture is decoded to cover, and a precache's size.
  static Size cover(double width, {bool pad = false}) => Size(width, width / _CardLook.of(pad).coverAspect);
}

/// What sets the iPhone's white card (01) and the iPad's bare one apart; the rest of the card is the same.
final class _CardLook {
  const _CardLook._({
    required this.coverAspect,
    required this.inset,
    required this.titleTop,
    required this.titleText,
    required this.titleHeight,
    required this.titleWeight,
    required this.footer,
    required this.footerText,
    required this.up,
    required this.upLead,
    required this.upDrop,
    required this.more,
    required this.moreShift,
    required this.moreTarget,
    required this.statText,
    required this.statWeight,
    required this.statIcon,
    required this.statLead,
    required this.statTrail,
    required this.statIconGap,
    required this.statGap,
    required this.statCentre,
    required this.shade,
  });

  static const phone = _CardLook._(
    coverAspect: BiliMetrics.coverAspect,
    inset: BiliMetrics.cardInset,
    titleTop: BiliMetrics.cardTitleTop,
    titleText: BiliMetrics.cardTitleText,
    titleHeight: BiliMetrics.cardTitleLine / BiliMetrics.cardTitleText,
    titleWeight: null,
    footer: FeedCardSize.footerHeight,
    footerText: BiliMetrics.cardFooterText,
    up: Size(40 / 3, 34 / 3),
    upLead: _UpIcon.lead,
    upDrop: _UpIcon.drop,
    more: BiliMetrics.cardFooterText + 4,
    moreShift: 0,
    moreTarget: Size.square(BiliMetrics.cardMoreTarget),
    statText: BiliMetrics.cardStatText,
    statWeight: null,
    statIcon: Size(BiliMetrics.cardStatIconWidth, BiliMetrics.cardStatIconHeight),
    statLead: BiliMetrics.cardStatLead,
    statTrail: BiliMetrics.cardStatTrail,
    statIconGap: BiliMetrics.cardStatIconGap,
    statGap: BiliMetrics.cardStatGap,
    statCentre: BiliMetrics.cardStatCentre,
    shade: BiliMetrics.coverShadeHeight,
  );

  static const pad = _CardLook._(
    coverAspect: PadHomeTheme.coverAspect,
    inset: 0,
    titleTop: PadHomeTheme.titleTop,
    titleText: PadHomeTheme.titleText,
    titleHeight: PadHomeTheme.titleLine / PadHomeTheme.titleText,
    titleWeight: PadHomeTheme.titleWeight,
    footer: PadHomeTheme.footer,
    footerText: PadHomeTheme.footerText,
    up: Size(PadHomeTheme.upWidth, PadHomeTheme.upHeight),
    upLead: 0,
    upDrop: PadHomeTheme.upDrop,
    more: PadHomeTheme.more,
    moreShift: PadHomeTheme.moreTarget / 2 - PadHomeTheme.moreRight,
    moreTarget: Size(PadHomeTheme.moreTarget, PadHomeTheme.footer),
    statText: PadHomeTheme.statText,
    statWeight: PadHomeTheme.statWeight,
    statIcon: Size(PadHomeTheme.statIconWidth, PadHomeTheme.statIconHeight),
    statLead: PadHomeTheme.statInset,
    statTrail: PadHomeTheme.statInset,
    statIconGap: PadHomeTheme.statIconGap,
    statGap: PadHomeTheme.statGap,
    statCentre: PadHomeTheme.statCentre,
    shade: PadHomeTheme.shade,
  );

  static _CardLook of(bool pad) => pad ? _CardLook.pad : phone;

  final double coverAspect;
  final double inset;
  final double titleTop;
  final double titleText;

  /// A title line, as a multiple of [titleText].
  final double titleHeight;
  final FontWeight? titleWeight;
  final double footer;
  final double footerText;

  /// The UP icon, from [upLead] past the inset and [upDrop] under the footer's middle.
  final Size up;
  final double upLead;
  final double upDrop;

  /// ⋮, drawn [moreShift] right of its target's middle.
  final double more;
  final double moreShift;
  final Size moreTarget;
  final double statText;
  final FontWeight? statWeight;
  final Size statIcon;
  final double statLead;
  final double statTrail;
  final double statIconGap;
  final double statGap;
  final double statCentre;
  final double shade;

  TextStyle get title =>
      TextStyle(fontSize: titleText, fontWeight: titleWeight, color: BiliColors.text, height: titleHeight);
  TextStyle get owner => TextStyle(fontSize: footerText, color: BiliColors.secondaryText, height: 1);
}

/// One 推荐 card (01): the cover with counts and duration, a two-line title, and the tag,
/// uploader and ⋮ footer; on the iPad with no white of its own, only the cover's corners round. It gives a little under the finger. [onOpen] gets the card's [ZoomSource], for the swipe
/// back into it. ⋮ opens its sheet (90); after 不感兴趣 ([dislike] set) the card shows [FeedDislikedCard] (91) instead.
class FeedCardView extends StatefulWidget {
  const FeedCardView({
    super.key,
    required this.card,
    required this.onOpen,
    required this.onWatchLater,
    this.dislike,
    this.onDislike,
    this.onUndo,
    this.onReason,
  });

  final FeedCard card;
  final ValueChanged<ZoomSource> onOpen;
  final VoidCallback onWatchLater;

  /// The card's 不感兴趣 while it stands.
  final CardDislike? dislike;

  /// 不感兴趣 with one of the card's reasons (the video's or the uploader's).
  final ValueChanged<FeedReason>? onDislike;
  final VoidCallback? onUndo;

  /// The reasons sheet's pick.
  final ValueChanged<FeedReason>? onReason;

  /// Gets [url] ready as a card with a [size] cover box asks for it (the same preset), so the card draws it the frame
  /// it comes.
  static Future<bool> precacheCover(BuildContext context, String? url, Size size) =>
      RemoteImage.precache(context, url, size: size, cover: true, preset: _preset(context));

  /// The iPhone app's 4:3 preset; the iPad's 16:9 boxes take [CoverPreset.forBox]'s.
  static CoverPreset? _preset(BuildContext context) => FormFactor.of(context).isPad ? null : CoverPreset.feed;

  /// Covers say 0:18, not 00:18 (01).
  static String duration(int seconds) {
    final clock = TimeFormat.clock(seconds.toDouble());
    return clock.startsWith('0') && clock.length == 5 ? clock.substring(1) : clock;
  }

  @override
  State<FeedCardView> createState() => _FeedCardViewState();
}

class _FeedCardViewState extends State<FeedCardView> {
  bool _pressed = false;

  /// A finger on the uploader: the card's own tap still sees it (and may pass its press-down deadline), but it neither
  /// shrinks the card nor opens the video.
  bool _onUploader = false;

  void _press(bool pressed) {
    if (pressed && _onUploader) return;
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  /// The footer shows the uploader unless a reason tag stands in its place (01's 2万点赞); a 竖屏 tag keeps it.
  static bool _showsUploader(FeedCard card) => card.reason?.isNotEmpty != true;

  VoidCallback? _uploaderTap(FeedCard card) {
    if (card.ownerMid <= 0 || card.ownerName.isEmpty || !_showsUploader(card)) return null;
    return () => openUploader(
      context,
      UploaderRef(mid: card.ownerMid, name: card.ownerName, face: card.ownerFace.isEmpty ? null : card.ownerFace),
    );
  }

  Future<void> _more() async {
    final card = widget.card;
    final choice = await showFeedMoreSheet(context, card);
    final dislike = card.dislike;
    switch (choice) {
      case null:
        return;
      case FeedMoreChoice.watchLater:
        widget.onWatchLater();
      case FeedMoreChoice.dislikeVideo:
        if (dislike?.video case final reason?) widget.onDislike?.call(reason);
      case FeedMoreChoice.dislikeUploader:
        if (dislike?.uploader case final reason?) widget.onDislike?.call(reason);
    }
  }

  Future<void> _reasons() async {
    final dislike = widget.card.dislike;
    if (dislike == null) return;
    final picked = await showFeedReasonsSheet(context, dislike);
    if (picked != null) widget.onReason?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final dislike = widget.dislike;
    final data = widget.card.dislike;
    final offersReasons = data != null && (data.tiles.isNotEmpty || data.repeated != null);
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FeedDislikeTheme.fadeIn,
      child: dislike == null
          ? ZoomSourceBox(key: const ValueKey('feed-card-live'), builder: _card)
          : FeedDislikedCard(
              key: const ValueKey('feed-card-disliked'),
              card: widget.card,
              onUndo: () => widget.onUndo?.call(),
              onReasons: offersReasons ? () => unawaited(_reasons()) : null,
            ),
    );
  }

  Widget _card(BuildContext context, ZoomSource source) {
    final card = widget.card;
    final pad = FormFactor.of(context).isPad;
    final look = _CardLook.of(pad);
    final openUploader = _uploaderTap(card);
    // Passthrough keeps the grid's tight size on the card.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        _body(context, card, pad, source, openUploader),
        // The uploader's own element, for the same reason as ⋮'s below; it spans the footer up to ⋮.
        if (openUploader != null)
          Positioned(
            left: look.inset,
            right: look.moreTarget.width,
            bottom: 0,
            height: look.footer,
            child: Semantics(
              key: const ValueKey('card-uploader-semantics'),
              container: true,
              button: true,
              label: card.ownerName,
              onTap: openUploader,
            ),
          ),
        // ⋮'s own element, over the footer's ⋮: inside the card's excluded subtree it could only be a custom action,
        // which Windows UIA (and so ghosthand) doesn't offer. Touches pass through it to the ⋮ under it.
        Positioned(
          right: 0,
          bottom: (look.footer - look.moreTarget.height) / 2,
          width: look.moreTarget.width,
          height: look.moreTarget.height,
          child: Semantics(
            key: const ValueKey('card-more-semantics'),
            container: true,
            button: true,
            label: '更多',
            onTap: () => unawaited(_more()),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, FeedCard card, bool pad, ZoomSource source, VoidCallback? openUploader) {
    final look = _CardLook.of(pad);
    final title = look.title;
    final cover = _Cover(card: card, look: look);
    final face = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pad) ClipRRect(borderRadius: BorderRadius.circular(PadIslandTheme.coverRadius), child: cover) else cover,
        Padding(
          padding: EdgeInsets.only(left: look.inset, right: look.inset, top: look.titleTop),
          child: SizedBox(
            height: FeedCardSize.titleHeight(MediaQuery.textScalerOf(context), pad: pad),
            child: Text(
              card.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: title,
              strutStyle: BiliFonts.strutOf(context, title),
            ),
          ),
        ),
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1,
          child: SizedBox(
            height: look.footer,
            child: Padding(
              padding: EdgeInsets.only(left: look.inset),
              child: Row(
                children: [
                  if (card.reason case final reason? when reason.isNotEmpty) ...[
                    _Tag(reason),
                    const Spacer(),
                  ] else ...[
                    if (card.isVertical) ...[const _Tag('竖屏', pad: _Tag.verticalPad), const SizedBox(width: 4)],
                    Expanded(child: _uploader(context, card, look, openUploader)),
                  ],
                  GestureDetector(
                    key: const ValueKey('card-more'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => unawaited(_more()),
                    child: SizedBox.fromSize(
                      size: look.moreTarget,
                      child: Transform.translate(
                        offset: Offset(look.moreShift, BiliMetrics.cardMoreDrop),
                        child: Icon(Icons.more_vert, size: look.more, color: BiliColors.secondaryText),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    // One element for VoiceOver, named by the title, with 稍后再看 as its action.
    return Semantics(
      button: true,
      label: card.title,
      onTap: () => widget.onOpen(source),
      customSemanticsActions: {const CustomSemanticsAction(label: '稍后再看'): widget.onWatchLater},
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: () => widget.onOpen(source),
        child: AnimatedScale(
          scale: _pressed ? BiliMetrics.pressedScale : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: pad
              ? face
              : ClipRRect(
                  borderRadius: BorderRadius.circular(BiliMetrics.cardRadius),
                  child: ColoredBox(color: BiliColors.card, child: face),
                ),
        ),
      ),
    );
  }

  /// The UP icon (none beside a 竖屏 tag) and the name, one tap to the space, only as wide as they are drawn.
  Widget _uploader(BuildContext context, FeedCard card, _CardLook look, VoidCallback? open) {
    final owner = look.owner;
    final name = Text(
      card.ownerName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: owner,
      strutStyle: BiliFonts.strutOf(context, owner),
    );
    final drawn = card.isVertical
        ? name
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _UpIcon(look),
              const SizedBox(width: _UpIcon.gap),
              Flexible(child: name),
            ],
          );
    if (open == null) return Align(alignment: Alignment.centerLeft, child: drawn);
    void lift() => _onUploader = false;
    return Align(
      alignment: Alignment.centerLeft,
      child: Listener(
        onPointerDown: (_) => _onUploader = true,
        onPointerUp: (_) => lift(),
        onPointerCancel: (_) => lift(),
        child: GestureDetector(
          key: const ValueKey('card-uploader'),
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: SizedBox(
            height: look.footer,
            child: Center(widthFactor: 1, child: drawn),
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.card, required this.look});

  final FeedCard card;
  final _CardLook look;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: look.coverAspect,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Hero(
          tag: VideoRoute.coverTag(card.bvid),
          // A cover still loading is the official flat grey with no shade, and a late one pops in (14).
          child: RemoteImage(
            card.cover,
            cover: true,
            preset: FeedCardView._preset(context),
            placeholder: const CoverPlaceholder(),
            fadeIn: false,
            overlay: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: look.shade,
                width: double.infinity,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [BiliColors.chromeShadeClear, BiliColors.coverShade],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: look.statLead,
          right: look.statTrail,
          bottom: 0,
          height: look.statCentre * 2,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1,
            child: DefaultTextStyle(
              style: TextStyle(
                fontFamily: BiliFonts.family,
                fontFamilyFallback: BiliFonts.fallback,
                fontSize: look.statText,
                fontWeight: look.statWeight,
                color: BiliColors.onCover,
              ),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              // On a card too narrow for them all, the counts give way before the duration does.
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        _StatIcon(_StatIcon.play, look.statIcon),
                        SizedBox(width: look.statIconGap),
                        Flexible(child: _StatText(card.viewsText ?? CountFormat.short(card.views))),
                        SizedBox(width: look.statGap),
                        _StatIcon(_StatIcon.danmaku, look.statIcon),
                        SizedBox(width: look.statIconGap),
                        Flexible(child: _StatText(card.danmakuText ?? CountFormat.short(card.danmaku))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  _StatText(FeedCardView.duration(card.duration)),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The official play or danmaku count icon, drawn white.
class _StatIcon extends StatelessWidget {
  const _StatIcon(this.asset, this.size);

  static const play = 'assets/images/card/stat_play.png';
  static const danmaku = 'assets/images/card/stat_danmaku.png';

  final String asset;
  final Size size;

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    width: size.width,
    height: size.height,
    color: BiliColors.onCover,
    colorBlendMode: BlendMode.srcIn,
    excludeFromSemantics: true,
  );
}

class _StatText extends StatelessWidget {
  const _StatText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Transform.translate(offset: const Offset(0, BiliMetrics.cardStatTextDrop), child: Text(text));
}

/// The official UP icon (`ic_info_uploader_name`, cut to its ink), in the name's grey. On 01 its ink starts [lead]
/// past the card's inset and 17 px before the name's first glyph's ink ([gap] to the name's box), and sits [drop]
/// under the footer's middle, where the name's glyphs are centred.
class _UpIcon extends StatelessWidget {
  const _UpIcon(this.look);

  final _CardLook look;

  static const lead = 4 / 3;
  static const gap = 5.0;
  static const drop = 1 / 3;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: look.upLead),
    child: Transform.translate(
      offset: Offset(0, look.upDrop),
      child: Image.asset(
        'assets/images/card/up_badge.png',
        key: const ValueKey('card-up-icon'),
        width: look.up.width,
        height: look.up.height,
        color: BiliColors.secondaryText,
        colorBlendMode: BlendMode.srcIn,
        excludeFromSemantics: true,
      ),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.pad = 4});

  /// 01's 竖屏 pill is 28 pt, its ink 11 px in from each side where a reason tag's is 14 px in.
  static const verticalPad = 3.0;

  final String text;
  final double pad;

  static TextStyle get _style => TextStyle(fontSize: BiliMetrics.cardTagText, color: BiliColors.reason, height: 1);

  @override
  Widget build(BuildContext context) => Container(
    height: BiliMetrics.cardTagHeight,
    padding: EdgeInsets.symmetric(horizontal: pad),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: BiliColors.reasonTint, borderRadius: BorderRadius.circular(2)),
    child: Text(text, maxLines: 1, style: _style, strutStyle: BiliFonts.strutOf(context, _style)),
  );
}

/// A card's outline while the first page loads, a light band sweeping across it.
class FeedCardSkeleton extends StatelessWidget {
  const FeedCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = FormFactor.of(context).isPad;
    final look = _CardLook.of(pad);
    // Inside the card, so the sweep lights only the grey shapes and not the white around them.
    final shapes = Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: look.coverAspect,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: BiliColors.shimmerBase,
                borderRadius: pad ? BorderRadius.circular(PadIslandTheme.coverRadius) : null,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(left: look.inset, right: look.inset * 3, top: look.titleTop),
            child: SizedBox(
              height: FeedCardSize.titleHeight(MediaQuery.textScalerOf(context), pad: pad),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _Bar(),
                  FractionallySizedBox(widthFactor: 0.6, child: _Bar()),
                ],
              ),
            ),
          ),
          SizedBox(
            height: look.footer,
            child: Padding(
              padding: EdgeInsets.only(left: look.inset),
              child: const Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(widthFactor: 0.4, child: _Bar()),
              ),
            ),
          ),
        ],
      ),
    );
    if (pad) return shapes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(BiliMetrics.cardRadius),
      child: ColoredBox(color: BiliColors.card, child: shapes),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar();

  @override
  Widget build(BuildContext context) => Container(
    height: 12,
    decoration: BoxDecoration(color: BiliColors.shimmerBase, borderRadius: BorderRadius.circular(3)),
  );
}

/// Sweeps a light band across [child] every 1.3 s; still when the system asks for less motion.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      unawaited(_sweep.repeat());
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_sweep.isAnimating) return widget.child;
    return AnimatedBuilder(
      animation: _sweep,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) {
          final at = -1.0 + _sweep.value * 3;
          return LinearGradient(
            begin: Alignment(at - 1, -0.3),
            end: Alignment(at + 1, 0.3),
            colors: [BiliColors.shimmerBase, BiliColors.shimmerHighlight, BiliColors.shimmerBase],
            stops: const [0.35, 0.5, 0.65],
          ).createShader(bounds);
        },
        child: child,
      ),
    );
  }
}
