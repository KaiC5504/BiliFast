import 'dart:async';

import 'package:bili_core/api.dart' show VideoCard;
import 'package:bili_core/logic.dart' show CountFormat, TimeFormat;
import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/material.dart' show Icons, Material, MaterialType;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';

import '../../app/form_factor.dart';
import '../../player_ui/end_screen_portrait.dart' show CountGlyph, CountPainter;
import '../../shared/cover_preset.dart';
import '../../shared/menu.dart';
import '../../shared/pad_island.dart' show PadCardInsets;
import '../../shared/remote_image.dart';
import '../../shared/theme.dart';
import '../../space/uploader_tap.dart';
import '../video_route.dart';

/// The related videos under 简介 (03, 18), as a sliver: cover with duration, title, UP and counts, and ⋮ 稍后再看.
/// The web list carries no recommendation reason (03's orange tags come from the app's own feed), so every row shows
/// the UP badge, as 18 does. On the iPad the rows are larger and undivided: upright they stand two across under a
/// hairline that ends 简介's head, sideways ([column]) they are the right card's one column.
class RelatedSliver extends StatefulWidget {
  const RelatedSliver({
    super.key,
    required this.cards,
    required this.onOpen,
    required this.onWatchLater,
    this.column = false,
  });

  final List<VideoCard> cards;
  final ValueChanged<VideoCard> onOpen;
  final ValueChanged<VideoCard> onWatchLater;

  /// The iPad's right card sideways.
  final bool column;

  /// The covers say 2:55, not 02:55.
  static String duration(int seconds) {
    final clock = TimeFormat.clock(seconds.toDouble());
    return clock.length == 5 && clock.startsWith('0') ? clock.substring(1) : clock;
  }

  @override
  State<RelatedSliver> createState() => _RelatedSliverState();
}

class _RelatedSliverState extends State<RelatedSliver> {
  /// Bumped for each new list, so its rows come in again; rows built later, while scrolling, just appear.
  int _generation = 0;
  bool _revealing = false;

  @override
  void initState() {
    super.initState();
    _revealing = widget.cards.isNotEmpty;
  }

  @override
  void didUpdateWidget(RelatedSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.cards.firstOrNull?.bvid;
    final now = widget.cards.firstOrNull?.bvid;
    if (now != null && now != before) {
      _generation++;
      _revealing = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.cards;
    if (cards.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    if (_revealing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealing = false);
    }
    final still = MediaQuery.disableAnimationsOf(context);
    final seen = <String>{};
    final heroes = [for (final card in cards) seen.add(card.bvid)];
    final pad = FormFactor.of(context).isPad;
    final metrics = pad
        ? _RowMetrics.pad(widget.column ? PadIslandTheme.listInset : PadBodyTheme.relatedColumnGap / 2)
        : _RowMetrics.phone;
    Widget item(BuildContext context, int index) {
      final card = cards[index];
      final row = _RelatedRow(
        card: card,
        metrics: metrics,
        first: index == 0,
        hero: heroes[index],
        onOpen: () => widget.onOpen(card),
        onWatchLater: () => widget.onWatchLater(card),
      );
      return KeyedSubtree(
        key: ValueKey((_generation, card.bvid)),
        // Kept once the row is in: a list that grows would otherwise build the first rows' pictures anew.
        child: !still && index < IntroListTheme.revealRows
            ? _Reveal(plays: _revealing, delay: IntroListTheme.revealStagger * index, child: row)
            : row,
      );
    }

    if (pad && !widget.column) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              key: const ValueKey('related-hairline'),
              padding: const EdgeInsets.symmetric(horizontal: PadIslandTheme.infoInset),
              child: SizedBox(
                height: PageTheme.hairline,
                child: ColoredBox(color: BiliColors.divider),
              ),
            ),
          ),
          SliverPadding(
            // Each row holds half the room between the two columns at its sides.
            padding: const EdgeInsets.only(
              top: PadBodyTheme.relatedListTop,
              left: PadIslandTheme.infoInset - PadBodyTheme.relatedColumnGap / 2,
              right: PadIslandTheme.infoInset - PadBodyTheme.relatedColumnGap / 2,
            ),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: PadBodyTheme.relatedColumns,
                mainAxisExtent: metrics.rowHeight,
              ),
              itemCount: cards.length,
              itemBuilder: item,
            ),
          ),
        ],
      );
    }
    final list = SliverFixedExtentList.builder(
      itemExtent: metrics.rowHeight,
      itemCount: cards.length,
      itemBuilder: item,
    );
    if (pad) return list;
    return SliverPadding(
      padding: const EdgeInsets.only(top: IntroListTheme.sectionTop),
      sliver: list,
    );
  }
}

/// Calls [onNear] as the reader scrolls [child]'s own list down to within [screens] of its end, at most once a scroll.
/// The page moving the list itself, or a list so short that its end shows unscrolled, calls nothing.
class RelatedEndListener extends StatefulWidget {
  const RelatedEndListener({super.key, required this.onNear, required this.child});

  final VoidCallback? onNear;
  final Widget child;

  static const screens = 1.5;

  @override
  State<RelatedEndListener> createState() => _RelatedEndListenerState();
}

class _RelatedEndListenerState extends State<RelatedEndListener> {
  /// The reader's direction: idle while anything but a finger or a wheel moves the list.
  var _direction = ScrollDirection.idle;
  var _told = false;

  bool _heard(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    switch (notification) {
      case UserScrollNotification(:final direction):
        _direction = direction;
      case ScrollStartNotification():
        _told = false;
      // A list with no way left to go reports the drag as an overscroll where it doesn't bounce.
      case ScrollUpdateNotification(:final metrics) || OverscrollNotification(:final metrics):
        final near = metrics.extentAfter <= metrics.viewportDimension * RelatedEndListener.screens;
        if (_told || !near || _direction != ScrollDirection.reverse) break;
        if (widget.onNear case final onNear?) {
          _told = true;
          onNear();
        }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(onNotification: _heard, child: widget.child);
}

/// A related row's sizes, the iPhone's or the iPad's.
@immutable
final class _RowMetrics {
  const _RowMetrics({
    required this.pad,
    required this.gutter,
    required this.rowHeight,
    required this.coverTop,
    required this.coverWidth,
    required this.coverHeight,
    required this.coverRadius,
    required this.textGap,
    required this.titleLine,
    required this.titleLift,
    required this.uploaderCentre,
    required this.countsCentre,
    required this.metaLead,
    required this.metaGap,
    required this.countSpacing,
    required this.iconWidth,
    required this.iconHeight,
    required this.upFont,
    required this.upRadius,
    required this.moreCentreFromRight,
    required this.countsRight,
    required this.durationInset,
    required this.durationHeight,
    required this.durationPad,
    required this.durationRadius,
    required this.titleWeight,
  });

  static const phone = _RowMetrics(
    pad: false,
    gutter: BiliMetrics.gutter,
    rowHeight: IntroListTheme.relatedRowHeight,
    coverTop: IntroListTheme.relatedCoverTop,
    coverWidth: IntroListTheme.relatedCoverWidth,
    coverHeight: IntroListTheme.relatedCoverHeight,
    coverRadius: IntroListTheme.relatedCoverRadius,
    textGap: IntroListTheme.relatedTextGap,
    titleLine: IntroListTheme.relatedTitleLine,
    titleLift: IntroListTheme.relatedTitleLift,
    uploaderCentre: IntroListTheme.relatedUploaderCentre,
    countsCentre: IntroListTheme.relatedCountsCentre,
    metaLead: IntroListTheme.relatedMetaLead,
    metaGap: IntroListTheme.relatedMetaGap,
    countSpacing: IntroListTheme.relatedCountSpacing,
    iconWidth: BiliMetrics.endCountIconWidth,
    iconHeight: BiliMetrics.endCountIconHeight,
    upFont: BiliMetrics.endUpFont,
    upRadius: BiliMetrics.endUpRadius,
    moreCentreFromRight: IntroListTheme.moreCentreFromRight,
    countsRight: IntroListTheme.moreCentreFromRight + IntroListTheme.moreTarget / 2,
    durationInset: IntroListTheme.durationInset,
    durationHeight: IntroListTheme.durationHeight,
    durationPad: IntroListTheme.durationPad,
    durationRadius: IntroListTheme.durationRadius,
    titleWeight: null,
  );

  const _RowMetrics.pad(double gutter)
    : this(
        pad: true,
        gutter: gutter,
        rowHeight: PadBodyTheme.relatedRowHeight,
        coverTop: PadBodyTheme.relatedCoverTop,
        coverWidth: PadBodyTheme.relatedCoverWidth,
        coverHeight: PadBodyTheme.relatedCoverHeight,
        coverRadius: PadBodyTheme.relatedCoverRadius,
        textGap: PadBodyTheme.relatedTextGap,
        titleLine: PadBodyTheme.relatedTitleLine,
        titleLift: PadBodyTheme.relatedTitleLift,
        uploaderCentre: PadBodyTheme.relatedUploaderCentre,
        countsCentre: PadBodyTheme.relatedCountsCentre,
        metaLead: 0,
        metaGap: PadBodyTheme.relatedMetaGap,
        countSpacing: IntroListTheme.relatedCountSpacing,
        iconWidth: PadBodyTheme.relatedIconWidth,
        iconHeight: PadBodyTheme.relatedIconHeight,
        upFont: PadBodyTheme.relatedUpFont,
        upRadius: PadBodyTheme.relatedUpRadius,
        moreCentreFromRight: gutter + PadBodyTheme.moreInset,
        countsRight: gutter + PadBodyTheme.moreInset + PadBodyTheme.moreRoom,
        durationInset: PadBodyTheme.durationInset,
        durationHeight: PadBodyTheme.durationHeight,
        durationPad: PadBodyTheme.durationPad,
        durationRadius: PadBodyTheme.durationRadius,
        titleWeight: PadBodyTheme.relatedTitleWeight,
      );

  final bool pad;
  final double gutter;
  final double rowHeight;
  final double coverTop;
  final double coverWidth;
  final double coverHeight;
  final double coverRadius;
  final double textGap;
  final double titleLine;
  final double titleLift;
  final double uploaderCentre;
  final double countsCentre;
  final double metaLead;
  final double metaGap;
  final double countSpacing;
  final double iconWidth;
  final double iconHeight;
  final double upFont;
  final double upRadius;
  final double moreCentreFromRight;

  /// Where the counts' line ends, clear of ⋮.
  final double countsRight;
  final double durationInset;
  final double durationHeight;
  final double durationPad;
  final double durationRadius;
  final FontWeight? titleWeight;

  double get textLeft => gutter + coverWidth + textGap;
}

class _RelatedRow extends StatelessWidget {
  const _RelatedRow({
    required this.card,
    required this.metrics,
    required this.first,
    required this.hero,
    required this.onOpen,
    required this.onWatchLater,
  });

  final VideoCard card;
  final _RowMetrics metrics;
  final bool first;
  final bool hero;
  final VoidCallback onOpen;
  final VoidCallback onWatchLater;

  static const _nameSlop = 4.0;

  TextStyle get _meta => TextStyle(
    fontFamily: BiliFonts.family,
    fontSize: IntroListTheme.relatedMetaText,
    height: 1,
    color: BiliColors.secondaryText,
  );

  TextStyle get _count => _meta.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final coverTop = m.coverTop;
    final cover = RemoteImage(
      card.cover,
      size: Size(m.coverWidth, m.coverHeight),
      cover: true,
      preset: CoverPreset.related,
    );
    final title = TextStyle(
      fontFamily: BiliFonts.family,
      fontSize: IntroListTheme.relatedTitleText,
      height: m.titleLine / IntroListTheme.relatedTitleText,
      fontWeight: m.titleWeight,
      color: BiliColors.text,
    );
    final counts = Row(
      children: [
        _CountIcon(CountGlyph.views, metrics: m),
        SizedBox(width: m.metaGap),
        Text(CountFormat.short(card.views), style: _count, strutStyle: BiliFonts.strut(_count)),
        SizedBox(width: m.countSpacing),
        _CountIcon(CountGlyph.danmaku, metrics: m),
        SizedBox(width: m.metaGap),
        Text(CountFormat.short(card.danmaku), style: _count, strutStyle: BiliFonts.strut(_count)),
      ],
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1,
      child: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              button: true,
              label: card.title,
              onTap: onOpen,
              excludeSemantics: true,
              child: PressHighlight(
                onTap: onOpen,
                child: Stack(
                  children: [
                    if (!m.pad)
                      Positioned(
                        top: 0,
                        left: first ? 0 : IntroListTheme.relatedDividerInset,
                        right: 0,
                        height: BiliMetrics.panelHairline,
                        child: ColoredBox(color: BiliColors.divider),
                      ),
                    Positioned(
                      left: m.gutter,
                      top: coverTop,
                      width: m.coverWidth,
                      height: m.coverHeight,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(m.coverRadius),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (hero) Hero(tag: VideoRoute.coverTag(card.bvid), child: cover) else cover,
                            if (card.duration > 0)
                              Positioned(
                                right: m.durationInset,
                                bottom: m.durationInset,
                                height: m.durationHeight,
                                child: Container(
                                  alignment: Alignment.center,
                                  padding: EdgeInsets.symmetric(horizontal: m.durationPad),
                                  decoration: BoxDecoration(
                                    color: IntroListTheme.durationFill,
                                    borderRadius: BorderRadius.circular(m.durationRadius),
                                  ),
                                  child: Text(
                                    RelatedSliver.duration(card.duration),
                                    style: TextStyle(
                                      fontFamily: BiliFonts.family,
                                      fontSize: IntroListTheme.durationText,
                                      height: 1,
                                      color: BiliColors.onCover,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: m.textLeft,
                      right: m.gutter,
                      top: coverTop - m.titleLift,
                      child: Text(
                        card.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: title,
                        strutStyle: BiliFonts.strut(title),
                      ),
                    ),
                    _line(
                      m.uploaderCentre,
                      right: m.gutter,
                      Row(
                        children: [
                          _UpBadge(metrics: m),
                          SizedBox(width: m.metaGap),
                          Flexible(
                            child: Text(
                              card.ownerName,
                              style: _meta,
                              strutStyle: BiliFonts.strut(_meta),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _line(
                      m.countsCentre,
                      right: m.countsRight,
                      // The iPad's narrowest rows shrink two long counts a little rather than run them under ⋮.
                      m.pad ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: counts) : counts,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (card.ownerMid > 0 && card.ownerName.isNotEmpty) _uploaderTarget(context),
          Positioned(
            right: m.moreCentreFromRight - IntroListTheme.moreTarget / 2,
            top: coverTop + m.countsCentre - IntroListTheme.moreTarget / 2,
            width: IntroListTheme.moreTarget,
            height: IntroListTheme.moreTarget,
            child: _More(onWatchLater: onWatchLater),
          ),
        ],
      ),
    );
  }

  /// The uploader's name opens them: a target of its own over the row, as wide as the name draws, so a tap on it
  /// neither opens the video nor lights the row. Below, the slop stops halfway to the counts.
  Widget _uploaderTarget(BuildContext context) {
    final m = metrics;
    const line = IntroListTheme.relatedMetaLine;
    final below = clampDouble((m.countsCentre - m.uploaderCentre - line) / 2, 0, _nameSlop);
    void open() => openUploader(
      context,
      UploaderRef(mid: card.ownerMid, name: card.ownerName, face: card.ownerFace.isEmpty ? null : card.ownerFace),
    );
    return Positioned(
      left: m.textLeft + m.metaLead + m.iconWidth + m.metaGap,
      right: m.gutter,
      top: m.coverTop + m.uploaderCentre - line / 2 - _nameSlop,
      height: line + _nameSlop + below,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final name = TextPainter(
            text: TextSpan(text: card.ownerName, style: DefaultTextStyle.of(context).style.merge(_meta)),
            strutStyle: BiliFonts.strut(_meta),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            locale: Localizations.maybeLocaleOf(context),
            maxLines: 1,
            ellipsis: '…',
          )..layout(maxWidth: constraints.maxWidth);
          final width = name.width;
          name.dispose();
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              width: width,
              height: constraints.maxHeight,
              child: Semantics(
                button: true,
                label: card.ownerName,
                onTap: open,
                excludeSemantics: true,
                child: GestureDetector(
                  key: const ValueKey('related-uploader'),
                  behavior: HitTestBehavior.opaque,
                  onTap: open,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// A line of meta text centred [centre] below the cover's top.
  Widget _line(double centre, Widget child, {required double right}) => Positioned(
    left: metrics.textLeft + metrics.metaLead,
    right: right,
    top: metrics.coverTop + centre - IntroListTheme.relatedMetaLine / 2,
    height: IntroListTheme.relatedMetaLine,
    child: child,
  );
}

class _UpBadge extends StatelessWidget {
  const _UpBadge({required this.metrics});

  final _RowMetrics metrics;

  @override
  Widget build(BuildContext context) => Container(
    width: metrics.iconWidth,
    height: metrics.iconHeight,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      border: Border.all(color: IntroListTheme.iconInk, width: BiliMetrics.endUpBorder),
      borderRadius: BorderRadius.circular(metrics.upRadius),
    ),
    child: Text(
      'UP',
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: BiliFonts.family,
        color: IntroListTheme.iconInk,
        fontSize: metrics.upFont,
        fontWeight: FontWeight.bold,
        height: 1,
      ),
    ),
  );
}

class _CountIcon extends StatelessWidget {
  const _CountIcon(this.glyph, {required this.metrics});

  final CountGlyph glyph;
  final _RowMetrics metrics;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(metrics.iconWidth, metrics.iconHeight),
    painter: CountPainter(glyph, color: IntroListTheme.iconInk),
  );
}

class _More extends StatelessWidget {
  const _More({required this.onWatchLater});

  final VoidCallback onWatchLater;

  void _open(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    unawaited(
      Navigator.of(context).push(
        _RelatedMenuRoute(
          anchor: anchor,
          card: PadCardInsets.cardOf(context),
          reduceMotion: MediaQuery.disableAnimationsOf(context),
          onWatchLater: onWatchLater,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '更多',
    onTap: () => _open(context),
    excludeSemantics: true,
    child: GestureDetector(
      key: const ValueKey('related-more'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context),
      child: const Center(
        child: CustomPaint(
          size: Size(IntroListTheme.moreDot, IntroListTheme.moreDot * 3 + IntroListTheme.moreDotGap * 2),
          painter: _DotsPainter(),
        ),
      ),
    ),
  );
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = IntroListTheme.iconInk;
    const radius = IntroListTheme.moreDot / 2;
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        Offset(radius, radius + i * (IntroListTheme.moreDot + IntroListTheme.moreDotGap)),
        radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DotsPainter oldDelegate) => false;
}

/// ⋮'s menu, as the feed card's: frosted glass growing out of the dots, below them or, near the bottom, above.
class _RelatedMenuRoute extends PopupRoute<void> {
  _RelatedMenuRoute({required this.anchor, required this.card, required this.reduceMotion, required this.onWatchLater});

  final Rect anchor;

  /// The iPad's card the row is in, whose sides the menu keeps clear of; null for the screen's.
  final Rect? card;
  final bool reduceMotion;
  final VoidCallback onWatchLater;

  static const _height = BiliMetrics.menuRowHeight;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => '关闭菜单';

  @override
  Duration get transitionDuration => reduceMotion ? Duration.zero : const Duration(milliseconds: 220);

  @override
  Duration get reverseTransitionDuration => reduceMotion ? Duration.zero : const Duration(milliseconds: 150);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final below =
        anchor.bottom + BiliMetrics.cardMenuGap + _height <= screen.height - padding.bottom - BiliMetrics.gutter;
    final room = card ?? Offset.zero & screen;
    final left = clampDouble(
      anchor.right - BiliMetrics.cardMenuWidth,
      room.left + BiliMetrics.gutter,
      room.right - BiliMetrics.gutter - BiliMetrics.cardMenuWidth,
    );
    return Stack(
      children: [
        Positioned(
          left: left,
          top: below ? anchor.bottom + BiliMetrics.cardMenuGap : anchor.top - BiliMetrics.cardMenuGap - _height,
          child: ScaleTransition(
            alignment: below ? Alignment.topRight : Alignment.bottomRight,
            scale: Tween(begin: 0.8, end: 1.0).animate(animation),
            child: FadeTransition(
              opacity: animation,
              child: Material(
                type: MaterialType.transparency,
                child: GlassPanel(
                  width: BiliMetrics.cardMenuWidth,
                  child: MenuRow(
                    key: const ValueKey('related-watch-later'),
                    title: '稍后再看',
                    icon: Icons.schedule,
                    onTap: () {
                      Navigator.of(context).pop();
                      onWatchLater();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;

  CurvedAnimation? _curve;

  @override
  Animation<double> createAnimation() =>
      _curve = CurvedAnimation(parent: super.createAnimation(), curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);

  @override
  void dispose() {
    _curve?.dispose();
    super.dispose();
  }
}

/// Fades a row in while it rises into place, after [delay].
class _Reveal extends StatefulWidget {
  const _Reveal({required this.plays, required this.delay, required this.child});

  /// Read as the row is first built; without it the row just appears.
  final bool plays;
  final Duration delay;
  final Widget child;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: widget.delay + IntroListTheme.revealDuration,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _in,
    curve: Interval(widget.delay.inMicroseconds / _in.duration!.inMicroseconds, 1, curve: Curves.easeOutCubic),
  );

  @override
  void initState() {
    super.initState();
    widget.plays ? _in.forward().ignore() : _in.value = 1;
  }

  @override
  void dispose() {
    _curve.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (context, child) => Opacity(
      opacity: _curve.value,
      child: Transform.translate(offset: Offset(0, (1 - _curve.value) * IntroListTheme.revealRise), child: child),
    ),
  );
}
